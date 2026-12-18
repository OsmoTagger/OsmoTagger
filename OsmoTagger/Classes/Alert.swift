import UIKit

@MainActor
enum Alert {
    private static weak var current: UIView?

    static func showAlert(_ text: String, isBad: Bool = true) {
        guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
        current?.removeFromSuperview()
        let banner = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
        current = banner
        banner.layer.cornerRadius = 16
        banner.clipsToBounds = true
        banner.translatesAutoresizingMaskIntoConstraints = false
        let image = UIImageView(image: UIImage(systemName: isBad ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"))
        image.tintColor = isBad ? .systemOrange : .systemGreen
        image.setContentCompressionResistancePriority(.required, for: .horizontal)
        let label = UILabel()
        label.text = text
        label.font = .preferredFont(forTextStyle: .callout)
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0

        let content = UIStackView(arrangedSubviews: [image, label])
        content.alignment = .center
        content.spacing = 12
        content.translatesAutoresizingMaskIntoConstraints = false
        banner.contentView.addSubview(content)
        window.addSubview(banner)
        let safe = window.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            banner.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            banner.leadingAnchor.constraint(greaterThanOrEqualTo: safe.leadingAnchor, constant: 12),
            banner.widthAnchor.constraint(lessThanOrEqualToConstant: 440),
            banner.topAnchor.constraint(equalTo: safe.topAnchor, constant: 8),
            content.topAnchor.constraint(equalTo: banner.contentView.topAnchor, constant: 12),
            content.bottomAnchor.constraint(equalTo: banner.contentView.bottomAnchor, constant: -12),
            content.leadingAnchor.constraint(equalTo: banner.contentView.leadingAnchor, constant: 16),
            content.trailingAnchor.constraint(equalTo: banner.contentView.trailingAnchor, constant: -16),
        ])
        let dismiss = UISwipeGestureRecognizer(target: banner, action: #selector(UIView.removeFromSuperview))
        dismiss.direction = .up
        banner.addGestureRecognizer(dismiss)
        banner.addGestureRecognizer(UITapGestureRecognizer(target: banner, action: #selector(UIView.removeFromSuperview)))
        UIAccessibility.post(notification: .announcement, argument: text)
        DispatchQueue.main.asyncAfter(deadline: .now() + (isBad ? 6 : 3)) { [weak banner] in
            UIView.animate(withDuration: 0.2, animations: { banner?.alpha = 0 }) { _ in
                banner?.removeFromSuperview()
            }
        }
    }
}
