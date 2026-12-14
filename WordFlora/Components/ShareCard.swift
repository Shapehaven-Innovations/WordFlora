import SwiftUI

/// The picture people share. A fixed warm palette in both appearances, because it leaves the app as an image.
struct PlantShareCard: View {
    let plantName: String
    let botanicalName: String
    let imageName: String
    let fact: String

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "leaf.circle.fill").foregroundStyle(Color(hex: 0x2E7D32))
                Text("WordFlora").font(.system(.subheadline, design: .rounded, weight: .heavy)).foregroundStyle(Color(hex: 0x2C3E2C))
            }
            Image(imageName).resizable().scaledToFit().frame(height: 120)
            Text(plantName).font(.system(.title2, design: .rounded, weight: .bold)).foregroundStyle(Color(hex: 0x2C3E2C))
            Text(botanicalName).font(.system(.footnote, design: .rounded)).italic().foregroundStyle(Color(hex: 0x4A5C4A))
            Text(fact).font(.system(.callout, design: .rounded)).multilineTextAlignment(.center).foregroundStyle(Color(hex: 0x2C3E2C))
            Text("Guess words. Grow a garden.").font(.system(.caption, design: .rounded, weight: .semibold)).foregroundStyle(Color(hex: 0x8A5A00))
        }
        .padding(24)
        .frame(width: 320)
        .background(LinearGradient(colors: [Color(hex: 0xFFF4D6), Color(hex: 0xFAF7F0)], startPoint: .top, endPoint: .bottom))
        .clipShape(RoundedRectangle(cornerRadius: 24))
    }

    @MainActor
    func rendered() -> Image? {
        let r = ImageRenderer(content: self)
        r.scale = 3
        return r.uiImage.map { Image(uiImage: $0) }
    }
}

/// The Daily Bloom's share picture (13 and up): the BadgeShareCard conventions (4:5, fixed warm palette, light, one text
/// size). It shows the date, the petals kept and any helpers. It has no word and no name parameter, so neither can
/// appear on it.
struct DailyBloomShareCard: View {
    let date: Date
    let calendar: Calendar
    let petalsRemaining: Int
    let maxPetals: Int
    let helpers: Int

    private let ink = Color(hex: 0x2C3E2C), muted = Color(hex: 0x5A6B5A)
    private let petal = Color(hex: 0xE06C8A), spent = Color(hex: 0xC9C2B4)

    var body: some View {
        let kept = DailyBloomCardCopy.petals(remaining: petalsRemaining, max: maxPetals)
        VStack(spacing: 10) {
            Text(DailyBloomCardCopy.header).font(.system(.caption, design: .rounded, weight: .heavy)).tracking(1.2).foregroundStyle(muted)
            Text(DailyShare.dateLine(date: date, calendar: calendar)).font(.system(.title3, design: .rounded, weight: .bold))
                .foregroundStyle(ink)
            petalRing(kept: kept).frame(width: 160, height: 160).padding(.vertical, 6)
            Text(DailyBloomCardCopy.petalLine(remaining: petalsRemaining, max: maxPetals))
                .font(.system(.title2, design: .rounded, weight: .heavy)).foregroundStyle(ink)
            if let line = DailyBloomCardCopy.helperLine(helpers) {
                Label(line, systemImage: "leaf.fill").font(.system(.callout, design: .rounded, weight: .semibold)).foregroundStyle(muted)
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Image(systemName: "leaf.circle.fill").foregroundStyle(Color(hex: 0x2E7D32))
                Text("WordFlora · \(DailyBloomCardCopy.tagline)").font(.system(.caption, design: .rounded, weight: .heavy)).foregroundStyle(muted)
            }
        }
        .padding(24)
        .frame(width: 320, height: 400)
        .background(LinearGradient(colors: [Color(hex: 0xFFF4D6), Color(hex: 0xFAF7F0)], startPoint: .top, endPoint: .bottom))
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .environment(\.colorScheme, .light)
        .dynamicTypeSize(.large)        // the picture is the same at every text size
    }

    /// The petals kept in colour around a gold centre; the ones lost are pale.
    private func petalRing(kept: Int) -> some View {
        let count = max(1, maxPetals)
        return ZStack {
            ForEach(0..<count, id: \.self) { i in
                Ellipse().fill(i < kept ? petal : spent)
                    .frame(width: 44, height: 70)
                    .offset(y: -42)
                    .rotationEffect(.degrees(Double(i) / Double(count) * 360))
            }
            Circle().fill(Color(hex: 0xF2B632)).frame(width: 54, height: 54)
        }
    }

    @MainActor
    func rendered() -> Image? {
        let r = ImageRenderer(content: self)
        r.scale = 3
        return r.uiImage.map { Image(uiImage: $0) }
    }
}

/// The weekly note's share picture (13 and up): the PlantShareCard pattern, a fixed warm palette and 320 pt wide.
/// Only the week's rows (species names, never typed names), no date, no player name.
struct WeekShareCard: View {
    let rows: [String]

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "leaf.circle.fill").foregroundStyle(Color(hex: 0x2E7D32))
                Text(WeeklyNoteCopy.shareHeader).font(.system(.subheadline, design: .rounded, weight: .heavy)).foregroundStyle(Color(hex: 0x2C3E2C))
            }
            Text(WeeklyNoteCopy.title).font(.system(.title3, design: .rounded, weight: .bold)).foregroundStyle(Color(hex: 0x2C3E2C))
                .multilineTextAlignment(.center)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(rows, id: \.self) { row in
                    Label {
                        Text(row).font(.system(.callout, design: .rounded)).foregroundStyle(Color(hex: 0x2C3E2C))
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "leaf.fill").foregroundStyle(Color(hex: 0x2E7D32))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(WeeklyNoteCopy.tagline).font(.system(.caption, design: .rounded, weight: .semibold)).foregroundStyle(Color(hex: 0x8A5A00))
        }
        .padding(24)
        .frame(width: 320)
        .background(LinearGradient(colors: [Color(hex: 0xFFF4D6), Color(hex: 0xFAF7F0)], startPoint: .top, endPoint: .bottom))
        .clipShape(RoundedRectangle(cornerRadius: 24))
    }

    @MainActor
    func rendered() -> Image? {
        let r = ImageRenderer(content: self)
        r.scale = 3
        return r.uiImage.map { Image(uiImage: $0) }
    }
}
