import SwiftUI

/// The four templates in the backend's production baseline. Slugs let the
/// Design tab resolve a choice against the live catalog after optimization.
enum GalleryTemplate: String, CaseIterable, Identifiable, Sendable {
    case minimal = "minimal-ssr"
    case card = "card-ssr"
    case sidebar = "sidebar-ssr"
    case timeline = "timeline-ssr"

    var id: String { rawValue }

    var category: String {
        switch self {
        case .minimal: "traditional"
        case .card: "modern"
        case .sidebar: "corporate"
        case .timeline: "creative"
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .minimal: "Minimal Serif"
        case .card: "Card Modern"
        case .sidebar: "Sidebar Executive"
        case .timeline: "Timeline Flow"
        }
    }

    var accent: Color {
        switch self {
        case .minimal: Color(hex: "2563EB")
        case .card: Color(hex: "0369A1")
        case .sidebar: Color(hex: "047857")
        case .timeline: Color(hex: "7C3AED")
        }
    }
}

struct GuestDesignGallery: View {
    @Environment(LocalizationManager.self) private var localization
    @State private var previewTemplate: GalleryTemplate?
    let onChoose: (GalleryTemplate) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 142), spacing: AppSpacing.md)], spacing: AppSpacing.md) {
                    ForEach(GalleryTemplate.allCases) { template in
                        Button {
                            previewTemplate = template
                        } label: {
                            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                                GeometryReader { geometry in
                                    SampleTemplatePage(template: template)
                                        .frame(width: 300)
                                        .scaleEffect(geometry.size.width / 300, anchor: .topLeading)
                                        .environment(\.dynamicTypeSize, .large)
                                        .accessibilityHidden(true)
                                }
                                .aspectRatio(4.0 / 5.0, contentMode: .fit)
                                .background(.white)
                                .clipShape(.rect(cornerRadius: AppRadii.sm))

                                Text(template.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AppColors.textPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(AppSpacing.sm)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .glassCard(cornerRadius: AppRadii.md)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("design.gallery.\(template.id)")
                    }
                }
                .padding(Theme.pagePadding)
            }
            .screenBackground()
            .navigationTitle("Design")
            .navigationBarTitleDisplayMode(.inline)
        }
        .sheet(item: $previewTemplate) { template in
            NavigationStack {
                ScrollView {
                    SampleTemplatePage(template: template)
                        .clipShape(.rect(cornerRadius: AppRadii.sm))
                        .padding(Theme.pagePadding)
                }
                .screenBackground()
                .navigationTitle("Sample résumé")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { previewTemplate = nil }
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    Button {
                        previewTemplate = nil
                        onChoose(template)
                    } label: {
                        Label("Use this template", systemImage: "checkmark")
                            .font(.headline)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.vertical, AppSpacing.sm)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .foregroundStyle(.white)
                            .background(AppGradients.cta, in: .rect(cornerRadius: AppRadii.md))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("design.gallery.choose")
                    .padding(Theme.pagePadding)
                    .background(Theme.bgPrimary)
                }
            }
            .environment(\.layoutDirection, localization.layoutDirection)
        }
    }
}

/// A bundled illustration using the sample résumé and the visual structure of
/// each template. The saved résumé still uses the backend's live renderer.
struct SampleTemplatePage: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let template: GalleryTemplate

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            if template == .sidebar && !dynamicTypeSize.isAccessibilitySize {
                HStack(alignment: .top, spacing: AppSpacing.md) {
                    identity.frame(width: 96)
                    experience
                }
            } else {
                identity
                experience
            }
        }
        .fontDesign(template == .minimal ? .serif : .default)
        .padding(AppSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(Color(hex: "172033"))
        .background(.white)
    }

    private var identity: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            Text(template == .sidebar ? "Dana Cohen" : SampleCV.person)
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(template == .sidebar ? .white : Color(hex: "172033"))
            if template == .minimal {
                Rectangle().fill(template.accent).frame(height: 2).accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(template == .minimal ? 0 : AppSpacing.sm)
        .background {
            if template == .sidebar {
                template.accent
            } else if template == .card {
                template.accent.opacity(0.13)
            }
        }
    }

    private var experience: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Experience")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(template.accent)
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                ForEach(Array(SampleCV.cvLines.enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .firstTextBaseline, spacing: AppSpacing.sm) {
                        Circle()
                            .fill(template.accent)
                            .frame(width: 6, height: 6)
                            .accessibilityHidden(true)
                        Text(line)
                            .font(.footnote)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(alignment: .leading) {
                if template == .timeline {
                    Rectangle()
                        .fill(template.accent.opacity(0.25))
                        .frame(width: 1)
                        .padding(.leading, 2.5)
                        .accessibilityHidden(true)
                }
            }
            Text("Skills")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(template.accent)
            ForEach(Array(SampleCV.matches.enumerated()), id: \.offset) { _, line in
                Text(line).font(.footnote)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
