import UIKit

final class MapZoomButtonsView: UIStackView {
    let plusButton = MapButton(icon: "plus", label: "Zoom in")
    let minusButton = MapButton(icon: "minus", label: "Zoom out")
    let angleButton = MapButton(icon: "location.north.fill", label: "Reset north")

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        axis = .vertical
        spacing = 8
        [angleButton, plusButton, minusButton].forEach(addArrangedSubview)
        isHidden = AppSettings.settings.mapButtonsIsHidden
        AppSettings.settings.showMapButtonsClosure = { [weak self] hidden in
            self?.isHidden = hidden
        }
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }
}
