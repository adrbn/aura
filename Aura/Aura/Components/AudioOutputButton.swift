import SwiftUI
import AVKit
import AVFoundation

struct AirPlayButton: UIViewRepresentable {
    var accentColor: UIColor = .systemPink

    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.activeTintColor = accentColor
        picker.tintColor = .white.withAlphaComponent(0.6)
        return picker
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.activeTintColor = accentColor
    }
}

// MARK: - Audio Route Monitor

@Observable
final class AudioRouteMonitor {
    static let shared = AudioRouteMonitor()
    var routeIcon: String = "airplayaudio"
    var isExternalRoute: Bool = false

    private init() {
        updateRoute()
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            self?.updateRoute()
        }
    }

    /// Bluetooth tells an app the name of what it plays on, never that it is a car: a car is
    /// told by its make, or by the words car kits go by. "Mini", "Smart" and "Seat" are left out:
    /// more speakers and televisions than cars are named so.
    static func isCar(_ name: String) -> Bool {
        let words = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .split { !$0.isLetter }.map(String.init)
        return words.contains { carWords.contains($0) }
    }

    private static let carWords: Set<String> = [
        "car", "auto", "voiture", "carkit", "handsfreelink", "uconnect", "mmi", "carplay",
        "abarth", "acura", "alfa", "audi", "bentley", "bmw", "buick", "byd", "cadillac", "chevrolet",
        "chrysler", "citroen", "cupra", "dacia", "dodge", "ferrari", "fiat", "ford", "gmc",
        "honda", "hyundai", "infiniti", "jaguar", "jeep", "kia", "lancia", "lexus", "lincoln", "lynk",
        "maserati", "mazda", "mercedes", "mitsubishi", "nissan", "opel", "peugeot", "polestar",
        "porsche", "renault", "rover", "skoda", "subaru", "suzuki", "tesla", "toyota",
        "vauxhall", "volkswagen", "volvo", "vw",
    ]

    /// Smart glasses go by their maker's name: "RB Meta 00N4", "Meta RB Display", "Oakley Meta",
    /// or "RBM" and figures on the first ones. A Meta Quest is a headset, not glasses.
    static func isGlasses(_ name: String) -> Bool {
        let plain = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        return plain.hasPrefix("rbm") || glassesNames.contains { plain.contains($0) }
    }

    private static let glassesNames = [
        "rb meta", "meta rb", "ray-ban", "ray ban", "rayban", "oakley", "glasses", "lunettes", "eyewear",
        "spectacles", "bose frames", "echo frames", "xreal", "rokid", "rayneo", "vuzix",
    ]

    func updateRoute() {
        let route = AVAudioSession.sharedInstance().currentRoute
        guard let output = route.outputs.first else {
            routeIcon = "airplayaudio"
            isExternalRoute = false
            return
        }

        switch output.portType {
        case .bluetoothA2DP, .bluetoothLE, .bluetoothHFP:
            let name = output.portName.lowercased()
            if name.contains("airpod") {
                routeIcon = "airpodspro"
            } else if Self.isGlasses(output.portName) {
                routeIcon = "sunglasses.fill"
            } else if Self.isCar(output.portName) {
                routeIcon = "car.fill"
            } else {
                routeIcon = "hifispeaker.fill"
            }
            isExternalRoute = true
        case .headphones:
            routeIcon = "headphones"
            isExternalRoute = true
        case .airPlay:
            routeIcon = "airplayaudio"
            isExternalRoute = true
        case .carAudio:
            routeIcon = "car.fill"
            isExternalRoute = true
        case .usbAudio:
            routeIcon = "cable.connector"
            isExternalRoute = true
        case .builtInSpeaker, .builtInReceiver:
            routeIcon = "iphone"
            isExternalRoute = false
        default:
            routeIcon = "airplayaudio"
            isExternalRoute = false
        }
    }
}

// MARK: - Smart Audio Output Button

/// Container that forwards touches to a hidden AVRoutePickerView
class AudioOutputContainerView: UIView {
    let picker = AVRoutePickerView()
    let iconView = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear

        // Custom icon (visible). contentMode = .center (NOT scaleAspectFit): the image is
        // drawn at its natural symbol size and never rescaled by the box, so the per-symbol
        // pointSize alone controls the rendered size — predictable, and it can't quietly
        // shrink a wide glyph (airpods) or enlarge others the way a fitted box did.
        iconView.contentMode = .center
        iconView.isUserInteractionEnabled = false
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.tag = 999
        addSubview(iconView)
        NSLayoutConstraint.activate([
            iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 34),
            iconView.heightAnchor.constraint(equalToConstant: 34),
        ])

        // Hidden route picker (off-screen but in view hierarchy so it works)
        picker.translatesAutoresizingMaskIntoConstraints = false
        picker.isHidden = false
        addSubview(picker)
        NSLayoutConstraint.activate([
            picker.centerXAnchor.constraint(equalTo: centerXAnchor),
            picker.centerYAnchor.constraint(equalTo: centerYAnchor),
            picker.widthAnchor.constraint(equalToConstant: 0.1),
            picker.heightAnchor.constraint(equalToConstant: 0.1),
        ])
        picker.clipsToBounds = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        // Find the route picker's internal button and trigger it
        triggerRoutePicker()
    }

    /// The system's AirPlay and Bluetooth picker, opened from anywhere.
    static func presentRoutePicker() {
        guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
        let picker = AVRoutePickerView(frame: .zero)
        window.addSubview(picker)
        picker.subviews.compactMap { $0 as? UIButton }.first?.sendActions(for: .touchUpInside)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { picker.removeFromSuperview() }
    }

    private func triggerRoutePicker() {
        // AVRoutePickerView has an internal UIButton; simulate a tap on it
        for subview in picker.subviews {
            if let button = subview as? UIButton {
                button.sendActions(for: .touchUpInside)
                return
            }
        }
    }
}

struct AudioOutputButton: UIViewRepresentable {
    var accentColor: UIColor = .systemPink
    var routeIcon: String = "airplayaudio"
    var isExternalRoute: Bool = false

    func makeUIView(context: Context) -> AudioOutputContainerView {
        let container = AudioOutputContainerView()
        updateIcon(in: container)
        return container
    }

    func updateUIView(_ uiView: AudioOutputContainerView, context: Context) {
        updateIcon(in: uiView)
    }

    private func updateIcon(in container: AudioOutputContainerView) {
        // With contentMode .center, pointSize IS the rendered size. The neighbouring row
        // icons are .title2 (~22pt); these are tuned per-symbol to sit on the same optical
        // line (airpods is wide, so a touch smaller; iphone is tall+narrow, a touch smaller).
        let pointSize: CGFloat = switch routeIcon {
        case "airpodspro": 24   // wide+short glyph → needs a larger point size to match
        case "iphone": 20       // tall+narrow → a touch smaller so it doesn't tower
        case "headphones": 21
        case "sunglasses.fill": 20   // the widest of them
        default: 22
        }
        let config = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)
        container.iconView.image = UIImage(systemName: routeIcon, withConfiguration: config)
        container.iconView.tintColor = isExternalRoute ? accentColor : .white.withAlphaComponent(0.6)
    }
}

struct AudioOutputButtonWrapper: View {
    var accentColor: Color
    @State private var routeMonitor = AudioRouteMonitor.shared
    private var link: RemoteLink { RemoteLink.shared }
    private var cast: CastLink { CastLink.shared }

    var body: some View {
        Group {
            // With a Mac running Aura in reach, the output button picks where the music
            // plays: this iPhone, a Mac, or AirPlay and Bluetooth through the system's picker.
            if link.devices.isEmpty && link.connected == nil && cast.devices.isEmpty && cast.connected == nil {
                AudioOutputButton(
                    accentColor: UIColor(accentColor),
                    routeIcon: routeMonitor.routeIcon,
                    isExternalRoute: routeMonitor.isExternalRoute
                )
            } else {
                Menu {
                    Button { link.playHere(); cast.disconnect() } label: {
                        Label("This iPhone", systemImage: link.connected == nil && cast.connected == nil ? "checkmark" : "iphone")
                    }
                    ForEach(link.devices, id: \.self) { RemoteDeviceItem(device: $0) }
                    // Google Cast speakers and groups: the speaker fetches the songs from the server itself.
                    ForEach(cast.devices, id: \.self) { device in
                        Button { cast.connect(to: device) } label: {
                            Label {
                                Text(verbatim: device.name)
                            } icon: {
                                Image(systemName: cast.connected == device ? "checkmark" : device.isGroup ? "hifispeaker.2" : "hifispeaker")
                            }
                        }
                    }
                    Divider()
                    Button { AudioOutputContainerView.presentRoutePicker() } label: {
                        Label("AirPlay & Bluetooth", systemImage: "airplayaudio")
                    }
                } label: {
                    Image(systemName: link.connected?.symbol ?? (cast.connected != nil ? "hifispeaker.fill" : routeMonitor.routeIcon))
                        .font(.title2)
                        .foregroundStyle(link.connected != nil || cast.connected != nil || routeMonitor.isExternalRoute ? accentColor : .white.opacity(0.6))
                }
                .accessibilityLabel("Play on")
            }
        }
        .frame(width: 34, height: 34)
    }
}
