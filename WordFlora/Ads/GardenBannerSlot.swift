import SwiftUI
import GoogleMobileAds

/// The Garden's bottom banner slot (spec 1.3): the ordinary Garden banner (which reuses the Home unit), with the
/// caption row below as on Home. The slot takes the banner's real adaptive height (B4).
struct GardenBannerSlot: View {
    @Environment(AppModel.self) private var app
    @Environment(GameRouter.self) private var router
    @Binding var height: CGFloat

    var body: some View {
        if app.showBanner && app.decide(.banner(.garden)).isYes && app.ads.started {
            VStack(spacing: 2) {
                GardenAdBanner(height: $height)
                    .frame(height: height)
                HStack(spacing: 16) {
                    Button(AdFormatCopy.Banner.goAdFree) { router.go(.plus) }.tapTarget()
                    Link(AdFormatCopy.Banner.report, destination: Links.reportAd).tapTarget()
                }
                .font(Theme.font(.caption)).foregroundStyle(Color.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 4).frame(maxWidth: .infinity).background(Color.appBackground)
        }
    }
}

/// The Garden banner: one `BannerView` on the Garden unit, refreshed on the console's 60 s.
struct GardenAdBanner: UIViewRepresentable {
    @Binding var height: CGFloat

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.accessibilityIdentifier = "gardenBanner"
        #if DEBUG
        if AdsService.debugFakeBanners {
            attachFake(to: container)
            return container
        }
        #endif
        attach(to: container)
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {}

    private func attach(to container: UIView) {
        let b = BannerView(adSize: largeAnchoredAdaptiveBanner(width: AdBannerView.width))
        b.adUnitID = AdsService.unitID(.bannerGarden)
        b.rootViewController = AdsService.rootViewController()
        b.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(b)
        NSLayoutConstraint.activate([
            b.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            b.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        let h = b.adSize.size.height
        let binding = _height
        DispatchQueue.main.async { binding.wrappedValue = h }
        b.load(Request())
    }

    #if DEBUG
    /// `-uitest-ads-fake`: a plain labelled view instead of Google's banner.
    private func attachFake(to container: UIView) {
        let label = UILabel()
        label.text = "Test banner"
        label.font = .preferredFont(forTextStyle: .caption1)
        label.adjustsFontForContentSizeCategory = true
        label.textAlignment = .center
        label.backgroundColor = .secondarySystemBackground
        label.translatesAutoresizingMaskIntoConstraints = false
        label.isAccessibilityElement = true
        label.accessibilityIdentifier = "gardenBanner.fake.plain"
        container.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            label.topAnchor.constraint(equalTo: container.topAnchor),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
    }
    #endif
}

#if DEBUG
extension AdsService {
    /// `-uitest-ads-fake`: banners are plain labelled views (no Google request).
    static var debugFakeBanners: Bool { ProcessInfo.processInfo.arguments.contains("-uitest-ads-fake") }
}
#endif
