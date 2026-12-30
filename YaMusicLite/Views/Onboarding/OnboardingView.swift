import SwiftUI

private struct OnboardingSlide: Identifiable {
    let id: Int
    let icon: String
    let useAppMark: Bool
    let eyebrow: String
    let title: String
    let subtitle: String
    let tips: [(icon: String, text: String)]
}

struct OnboardingView: View {
    @EnvironmentObject private var settings: SettingsStore

    let onFinish: () -> Void

    @State private var currentPage = 0

    private let slides: [OnboardingSlide] = [
        OnboardingSlide(
            id: 0,
            icon: "waveform",
            useAppMark: true,
            eyebrow: "ДОБРО ПОЖАЛОВАТЬ",
            title: "Это Aether",
            subtitle: "Лёгкий OLED-плеер без лишнего мусора - только твоя музыка, чистый звук и быстрый интерфейс",
            tips: [
                ("hifispeaker.fill", "Lossless FLAC и MP3/AAC с предзагрузкой следующего трека"),
                ("paintpalette.fill", "5 акцентных тем и динамическая подсветка плеера под обложку"),
                ("lock.shield.fill", "Токены хранятся только локально на твоём iPhone")
            ]
        ),
        OnboardingSlide(
            id: 1,
            icon: "hand.point.up.left.fill",
            useAppMark: false,
            eyebrow: "УПРАВЛЕНИЕ И ЖЕСТЫ",
            title: "Всё на свайпах",
            subtitle: "Плеер заточен под управление одной рукой - без мелких кнопок и лишних переходов",
            tips: [
                ("arrow.left.arrow.right", "Свайп влево/вправо по мини-плееру или обложке переключает треки"),
                ("chevron.down", "Свайп вниз из любой точки полноэкранного плеера сворачивает его"),
                ("text.quote", "Прокрути экран плеера вниз (свайп вверх) - там скрыты текст, очередь и таймер сна")
            ]
        ),
        OnboardingSlide(
            id: 2,
            icon: "globe",
            useAppMark: false,
            eyebrow: "БЕЗ ОГРАНИЧЕНИЙ",
            title: "Без цензуры и удалённых",
            subtitle: "Слушай треки так, как их задумали артисты, даже если их убрали из основного каталога",
            tips: [
                ("flame.fill", "Запиканные треки автоматически подменяются версиями без цензуры"),
                ("exclamationmark.bubble.fill", "Услышал цензуру? Нажми «Сообщить о цензуре» в меню трека (...)"),
                ("magnifyingglass", "Вкладка «SoundCloud + YouTube» в Поиске ищет удалённые треки и целые плейлисты")
            ]
        ),
        OnboardingSlide(
            id: 3,
            icon: "arrow.down.circle.fill",
            useAppMark: false,
            eyebrow: "ОФЛАЙН И КАСТОМИЗАЦИЯ",
            title: "Настрой под себя",
            subtitle: "Скачивай музыку на телефон и оставляй на главном экране только то, чем реально пользуешься",
            tips: [
                ("airplane", "Кнопка скачивания сохраняет треки (включая SC и YouTube) для авиарежима"),
                ("square.grid.2x2.fill", "Кнопка сетки на Главной включает, скрывает и меняет порядок виджетов"),
                ("gearshape.fill", "В Настройках (шестерёнка сверху) есть выбор стиля волны, кроссфейд и Genius")
            ]
        )
    ]

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            // Subtle ambient glow at the top
            RadialGradient(
                colors: [
                    settings.accentColor.opacity(0.24),
                    settings.accentColor.opacity(0.05),
                    Color.clear
                ],
                center: .top,
                startRadius: 10,
                endRadius: 360
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    if currentPage < slides.count - 1 {
                        Button("Пропустить") {
                            finishOnboarding()
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.foregroundDim)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                    } else {
                        Color.clear.frame(height: 30)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)

                TabView(selection: $currentPage) {
                    ForEach(slides) { slide in
                        slideView(slide)
                            .tag(slide.id)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .animation(.easeInOut(duration: 0.25), value: currentPage)

                VStack(spacing: 20) {
                    HStack(spacing: 8) {
                        ForEach(slides.indices, id: \.self) { idx in
                            Capsule()
                                .fill(idx == currentPage ? settings.accentColor : Color.white.opacity(0.2))
                                .frame(width: idx == currentPage ? 24 : 7, height: 7)
                                .animation(.spring(response: 0.3, dampingFraction: 0.8), value: currentPage)
                        }
                    }

                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        if currentPage < slides.count - 1 {
                            withAnimation(.easeInOut(duration: 0.25)) {
                                currentPage += 1
                            }
                        } else {
                            finishOnboarding()
                        }
                    } label: {
                        Text(currentPage < slides.count - 1 ? "Далее" : "Начать слушать")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(settings.accentForegroundColor)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(settings.accentColor)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
                .padding(.top, 8)
            }
        }
        .preferredColorScheme(.dark)
    }

    private func slideView(_ slide: OnboardingSlide) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 22) {
                Spacer(minLength: 10)

                if slide.useAppMark {
                    Image("AetherMark")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 92, height: 92)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .stroke(Color.white.opacity(0.16), lineWidth: 1)
                        )
                        .shadow(color: settings.accentColor.opacity(0.45), radius: 24, y: 6)
                } else {
                    ZStack {
                        Circle()
                            .fill(settings.accentColor.opacity(0.16))
                            .frame(width: 92, height: 92)
                            .overlay(
                                Circle()
                                    .stroke(settings.accentColor.opacity(0.35), lineWidth: 1)
                            )
                        Image(systemName: slide.icon)
                            .font(.system(size: 36, weight: .semibold))
                            .foregroundStyle(settings.accentColor)
                    }
                    .shadow(color: settings.accentColor.opacity(0.32), radius: 20, y: 4)
                }

                VStack(spacing: 8) {
                    Text(slide.eyebrow)
                        .font(.system(size: 11, weight: .bold))
                        .tracking(1.3)
                        .foregroundStyle(settings.accentColor)

                    Text(slide.title)
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(Theme.foreground)
                        .multilineTextAlignment(.center)

                    Text(slide.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Theme.foregroundDim)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 8)
                }

                VStack(spacing: 10) {
                    ForEach(Array(slide.tips.enumerated()), id: \.offset) { _, tip in
                        HStack(alignment: .center, spacing: 14) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(settings.accentColor.opacity(0.14))
                                    .frame(width: 38, height: 38)
                                Image(systemName: tip.icon)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(settings.accentColor)
                            }

                            Text(tip.text)
                                .font(.subheadline)
                                .foregroundStyle(Theme.foreground.opacity(0.92))
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(13)
                        .background(Theme.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous)
                                .stroke(Theme.line, lineWidth: 0.9)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                    }
                }
                .padding(.top, 6)
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 16)
        }
    }

    private func finishOnboarding() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        onFinish()
    }
}
