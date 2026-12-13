import SwiftUI

struct BasicProfileEditorView: View {
    @EnvironmentObject private var store: HealthStore
    @Binding var draft: UserProfile
    @State private var saving = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                summary
                basicInfo
                habits
                history
                Button {
                    let snapshot = draft
                    saving = true
                    Task {
                        await store.saveProfile(snapshot)
                        saving = false
                    }
                } label: {
                    Label("保存个人健康档案至本机", systemImage: "checkmark.circle.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(ProfileStyle.ink)
                }
                .buttonStyle(.borderedProminent)
                .tint(ProfileStyle.mint)
                .disabled(saving)
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var summary: some View {
        let height = ProfileMeasurement.height.text(in: draft)
        let weight = ProfileMeasurement.weight.text(in: draft)
        let hasBMI = draft.heightCm > 0 && draft.weightKg > 0 && draft.bmi > 0 && draft.bmi.isFinite
        let details = [
            draft.gender.isEmpty ? "未指定" : draft.gender,
            draft.birthYear > 0 ? "\(draft.age)岁" : "出生年份未填",
            height.isEmpty ? "身高未填" : "\(height) cm",
            weight.isEmpty ? "体重未填" : "\(weight) kg"
        ]
        return VStack(alignment: .leading, spacing: 8) {
            Label("实时体质指数 (BMI)", systemImage: "scalemass.fill")
                .font(.subheadline.bold())
                .foregroundStyle(ProfileStyle.mint)
            HStack {
                Text(hasBMI ? String(format: "%.1f", draft.bmi) : "—")
                    .font(.title.bold().monospacedDigit())
                Text(hasBMI ? draft.bmiStatus : "待完善")
                    .font(.subheadline.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .foregroundStyle(ProfileStyle.ink)
                    .background(badgeColor, in: Capsule())
            }
            Text(details.joined(separator: " · ")).font(.footnote)
            Text("根据身高和体重计算，成年后显示成人分类")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.8))
        }
        .foregroundStyle(.white)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ProfileStyle.ink, in: RoundedRectangle(cornerRadius: 18))
    }

    private var badgeColor: Color {
        switch draft.bmiStatus {
        case "正常": return ProfileStyle.mint
        case "偏瘦": return .cyan
        case "超重": return .orange
        case "肥胖": return .pink
        default: return .white.opacity(0.8)
        }
    }

    private var basicInfo: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("个人基础信息").font(.headline)
            ProfileMeasurementRow(field: .birthYear, profile: $draft)
            Divider()
            ProfileMeasurementRow(field: .height, profile: $draft)
            Divider()
            ProfileMeasurementRow(field: .weight, profile: $draft)
            Text("性别").font(.subheadline.bold())
            ProfileChoiceGrid(options: includingExisting(draft.gender, in: ProfileOptions.genders),
                              isSelected: { $0 == draft.gender }) { draft.gender = $0 }
            Text("血型").font(.subheadline.bold())
            ProfileChoiceGrid(options: includingExisting(draft.bloodType, in: ProfileOptions.bloodTypes),
                              isSelected: { $0 == draft.bloodType }) { draft.bloodType = $0 }
            Group {
                Text("显示昵称").font(.subheadline.bold())
                TextField("我的健康档案", text: $draft.nickname)
                Text("真实姓名（用于脱敏）").font(.subheadline.bold())
                TextField("选填，仅存本机", text: $draft.realName)
            }
            .textFieldStyle(.roundedBorder)
        }
        .profileCard()
    }

    private func includingExisting(_ value: String, in options: [String]) -> [String] {
        value.isEmpty || options.contains(value) ? options : options + [value]
    }

    private var habits: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("生活习惯与健康目标").font(.headline)
            ProfileChoiceField(title: "日常作息", value: $draft.sleepHabit,
                               options: ProfileOptions.sleep, allowsMultiple: true)
            ProfileChoiceField(title: "饮食偏好与结构", value: $draft.dietHabit,
                               options: ProfileOptions.diet, allowsMultiple: true)
            ProfileChoiceField(title: "运动频率与形式", value: $draft.exerciseHabit,
                               options: ProfileOptions.exercise, allowsMultiple: true,
                               exclusiveGroups: [ProfileOptions.exerciseFrequency])
            ProfileChoiceField(title: "烟酒情况", value: $draft.smokingAlcohol,
                               options: ProfileOptions.smoking + ProfileOptions.alcohol, allowsMultiple: true,
                               exclusiveGroups: [ProfileOptions.smoking, ProfileOptions.alcohol])
            ProfileChoiceField(title: "久坐与压力", value: $draft.occupationStress,
                               options: ProfileOptions.stress, allowsMultiple: true,
                               exclusiveGroups: [ProfileOptions.pressure])
            ProfileChoiceField(title: "近期核心健康目标", value: $draft.healthGoals,
                               options: ProfileOptions.goals, allowsMultiple: true)
        }
        .profileCard()
    }

    @ViewBuilder private var history: some View {
        TagManagementSection(
            title: "过敏史 (Allergies)",
            subtitle: "选择曾确认的过敏原，就诊时请与医生再次核对",
            tags: $draft.allergies,
            presets: ProfileOptions.allergies,
            placeholder: "输入药物或食物过敏源…"
        )
        TagManagementSection(
            title: "既往病史 / 慢病状况",
            subtitle: "用于跨周期比对体检异常指标与复查随访节奏",
            tags: $draft.chronicConditions,
            presets: ProfileOptions.conditions,
            placeholder: "输入既往确诊疾病或手术史…"
        )
        TagManagementSection(
            title: "家族病史",
            subtitle: "辅助识别潜在遗传倾向并提供预防性体检筛查建议",
            tags: $draft.familyHistory,
            presets: ProfileOptions.family,
            placeholder: "如：父亲高血压…"
        )
    }
}
