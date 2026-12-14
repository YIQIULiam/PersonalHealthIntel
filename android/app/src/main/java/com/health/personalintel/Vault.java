package com.health.personalintel;

import android.content.Context;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.AtomicFile;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.util.*;
import javax.crypto.*;
import javax.crypto.spec.GCMParameterSpec;
import org.json.*;

/** One atomically replaced document plus immutable, separately encrypted originals. */
final class Vault {
    private static final String ALIAS = "phi.v1";
    private static final String STATE = "journal";
    private static final String SECRET = "openai-key";
    private final File directory;
    private final Set<String> pending = new HashSet<>();
    private SecretKey key;
    private boolean readable;

    Vault(Context context) {
        directory = new File(context.getNoBackupFilesDir(), "vault");
        directory.mkdirs();
    }

    private SecretKey getKey() throws Exception {
        if (key != null) return key;
        KeyStore ks = KeyStore.getInstance("AndroidKeyStore");
        ks.load(null);
        if (ks.containsAlias(ALIAS)) {
            key = (SecretKey) ks.getKey(ALIAS, null);
        } else {
            KeyGenerator generator = KeyGenerator.getInstance("AES", "AndroidKeyStore");
            generator.init(new KeyGenParameterSpec.Builder(ALIAS,
                KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256).build());
            key = generator.generateKey();
        }
        return key;
    }

    private AtomicFile file(String name) {
        if (!STATE.equals(name) && !SECRET.equals(name) && !name.matches("[0-9a-f-]{36}")) throw new IllegalArgumentException();
        return new AtomicFile(new File(directory, name));
    }

    private void write(String name, byte[] bytes) throws Exception {
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.ENCRYPT_MODE, getKey());
        cipher.updateAAD(name.getBytes(StandardCharsets.UTF_8));
        byte[] encrypted = cipher.doFinal(bytes);
        AtomicFile dest = file(name);
        FileOutputStream out = dest.startWrite();
        try {
            out.write(cipher.getIV());
            out.write(encrypted);
            out.getFD().sync();
            dest.finishWrite(out);
        } catch (Exception e) {
            dest.failWrite(out);
            throw e;
        }
    }

    synchronized byte[] read(String name) throws Exception {
        byte[] bytes = file(name).readFully();
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.DECRYPT_MODE, getKey(), new GCMParameterSpec(128, bytes, 0, 12));
        cipher.updateAAD(name.getBytes(StandardCharsets.UTF_8));
        return cipher.doFinal(bytes, 12, bytes.length - 12);
    }

    synchronized String load() throws Exception {
        File main = new File(directory, STATE);
        String text = main.exists() || new File(directory, STATE + ".bak").exists()
            ? new String(read(STATE), StandardCharsets.UTF_8) : "";
        if (!text.isEmpty()) {
            Set<String> live = originals(new JSONObject(text));
            purge(live);
        } else {
            purge(Collections.emptySet());
        }
        readable = true;
        return text;
    }

    synchronized void commit(String text) throws Exception {
        if (!readable) throw new IllegalStateException();
        Set<String> live = originals(new JSONObject(text));
        for (String id : live) {
            if (!file(id).getBaseFile().exists()) throw new IOException();
        }
        write(STATE, text.getBytes(StandardCharsets.UTF_8));
        pending.removeAll(live);
        purge(live);
    }

    private Set<String> originals(JSONObject state) throws JSONException {
        if (state.getInt("version") != 1) throw new JSONException("unsupported version");
        Set<String> live = new HashSet<>();
        JSONArray items = state.getJSONArray("records");
        for (int i = 0; i < items.length(); i++) {
            JSONObject rec = items.getJSONObject(i);
            JSONObject single = rec.optJSONObject("file");
            if (single != null) {
                String id = single.getString("id");
                if (!id.matches("[0-9a-f-]{36}")) throw new JSONException("invalid file ID");
                live.add(id);
            }
            JSONArray files = rec.optJSONArray("files");
            if (files != null) {
                for (int k = 0; k < files.length(); k++) {
                    JSONObject f = files.optJSONObject(k);
                    if (f == null) continue;
                    String id = f.getString("id");
                    if (!id.matches("[0-9a-f-]{36}")) throw new JSONException("invalid file ID");
                    live.add(id);
                }
            }
        }
        return live;
    }

    private void purge(Set<String> live) {
        String[] names = directory.list();
        if (names == null) return;
        for (String name : names) {
            if (name.matches("[0-9a-f-]{36}") && !live.contains(name) && !pending.contains(name))
                file(name).delete();
        }
    }

    synchronized String stage(byte[] bytes) throws Exception {
        String id = UUID.randomUUID().toString();
        write(id, bytes);
        pending.add(id);
        return id;
    }

    synchronized void discard(String id) {
        if (pending.remove(id)) file(id).delete();
    }

    synchronized boolean hasApiKeyFile() {
        return file(SECRET).getBaseFile().exists() || new File(directory, SECRET + ".bak").exists();
    }

    synchronized String loadApiKey() throws Exception {
        if (!hasApiKeyFile()) return null;
        return new String(read(SECRET), StandardCharsets.UTF_8);
    }

    synchronized void setApiKey(String value) throws Exception {
        if (value == null) {
            file(SECRET).delete();
            if (hasApiKeyFile()) throw new IOException();
        } else write(SECRET, value.getBytes(StandardCharsets.UTF_8));
    }
}
