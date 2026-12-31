import SwiftUI
import UIKit

struct AuthView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore
    @State private var showOAuthSheet = false
    @State private var showManualToken = false
    @State private var manualToken = ""
    @State private var isSubmitting = false

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                Spacer(minLength: 28)

                // Brand Header
                VStack(spacing: 14) {
                    Image("AetherMark")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 92, height: 92)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .stroke(settings.accentColor.opacity(0.45), lineWidth: 1.2)
                        )
                        .shadow(color: settings.accentColor.opacity(0.35), radius: 18, x: 0, y: 8)

                    Text("Aether")
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.foreground)

                    Text("Независимый OLED-плеер для твоей музыки")
                        .font(.subheadline)
                        .foregroundStyle(Theme.foregroundDim)
                        .multilineTextAlignment(.center)
                }

                // Primary OAuth Login Card
                VStack(spacing: 14) {
                    Button {
                        showOAuthSheet = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "person.badge.key.fill")
                                .font(.headline)
                            Text("Войти через Яндекс ID")
                                .font(.headline)
                        }
                        .foregroundStyle(settings.accentForegroundColor)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(settings.accentColor)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                    }
                    .disabled(isSubmitting)

                    Text("Откроется официальная страница Яндекс OAuth. Токен перехватится автоматически и сохранится в iOS Keychain.")
                        .font(.caption)
                        .foregroundStyle(Theme.foregroundFaint)
                        .multilineTextAlignment(.center)
                }
                .padding(18)
                .background(Theme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.radiusLarge, style: .continuous)
                        .stroke(Theme.line, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: Theme.radiusLarge, style: .continuous))

                // Collapsible Manual Token Fallback
                DisclosureGroup(isExpanded: $showManualToken) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            SecureField("y0_AgAAAA...", text: $manualToken)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(.callout.monospaced())
                                .foregroundStyle(Theme.foreground)
                                .padding(12)
                                .background(Theme.surface2)
                                .clipShape(RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))

                            Button {
                                if let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines), !clip.isEmpty {
                                    manualToken = clip
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                } else {
                                    appState.showToast("Буфер обмена пуст")
                                }
                            } label: {
                                Image(systemName: "doc.on.clipboard")
                                    .font(.body)
                                    .foregroundStyle(Theme.foreground)
                                    .frame(width: 44, height: 44)
                                    .background(Theme.surface2)
                                    .clipShape(RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))
                            }
                        }

                        Button {
                            Task { await submit(token: manualToken) }
                        } label: {
                            HStack {
                                if isSubmitting {
                                    ProgressView()
                                        .tint(Theme.foreground)
                                } else {
                                    Text("Войти по токену")
                                        .font(.subheadline.weight(.semibold))
                                }
                            }
                            .foregroundStyle(Theme.foreground)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Theme.elevated)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))
                        }
                        .disabled(manualToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSubmitting)
                    }
                    .padding(.top, 12)
                } label: {
                    Text("Войти по токену вручную")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.foregroundDim)
                }
                .tint(settings.accentColor)
                .padding(16)
                .background(Theme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.radiusLarge, style: .continuous)
                        .stroke(Theme.line, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: Theme.radiusLarge, style: .continuous))

                if let err = appState.authError {
                    Text(err)
                        .font(.footnote)
                        .foregroundStyle(Theme.danger)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 8)
                }

                Spacer(minLength: 24)
            }
            .padding(.horizontal, 20)
        }
        .background(Theme.background.ignoresSafeArea())
        .sheet(isPresented: $showOAuthSheet) {
            NavigationStack {
                YandexOAuthWebView(url: YandexAPIClient.oauthAuthorizeURL) { capturedToken in
                    showOAuthSheet = false
                    Task { await submit(token: capturedToken) }
                }
                .navigationTitle("Вход в Яндекс")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Закрыть") {
                            showOAuthSheet = false
                        }
                    }
                }
            }
            .preferredColorScheme(.dark)
            .tint(settings.accentColor)
        }
    }

    private func submit(token: String) async {
        isSubmitting = true
        await appState.signIn(withToken: token)
        isSubmitting = false
    }
}
