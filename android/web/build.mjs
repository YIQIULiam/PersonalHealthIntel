import { build } from 'esbuild';
import { copyFileSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { resolve, join } from 'node:path';
import { fileURLToPath } from 'node:url';
const dir = fileURLToPath(new URL('.', import.meta.url));
const destination = resolve(process.argv[2]);
mkdirSync(destination,{recursive:true});
const result = await build({entryPoints:[join(dir,'sender.mjs')],bundle:true,write:false,format:'iife',
  minify:true,platform:'browser',target:'safari15',legalComments:'inline'});
const html=readFileSync(join(dir,'sender.html'),'utf8');
writeFileSync(join(destination,'sender.html'),html.replace('/* BUNDLE */',()=>result.outputFiles[0].text));
copyFileSync(join(dir,'node_modules/qrcode-generator/dist/qrcode.mjs'),join(destination,'qr.mjs'));
const read=f=>readFileSync(join(dir,f),'utf8');
const mit=read('node_modules/@noble/ciphers/LICENSE');
const terms=mit.slice(mit.indexOf('Permission is hereby granted'));
if (!terms.startsWith('Permission is hereby granted')) throw Error('Missing MIT terms');
writeFileSync(join(destination,'notices.txt'),[
  '智健档案 · Personal Health Intel\nRequired Notice: Copyright © 2026 YIQIULiam\n自 1.1.0 起，自有代码采用非商业许可。商业用途请先另行取得授权。',read('../../LICENSE'),
  'qrcode-generator · Copyright (c) 2009 Kazuhiko Arase (MIT)',terms,'@noble/ciphers',mit
].join('\n\n'));
