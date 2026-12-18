import UIKit

final class TagInputCell: UITableViewCell, UITextFieldDelegate {
    private let fixedKey: String?
    private let original: String
    private let existing: [String: String]
    private let keyField = UITextField()
    private let valueField = UITextField()
    private let hours = UIButton(type: .system)
    private let save = UIButton(type: .system)
    private let warning = UILabel()
    private let suggestions = UIStackView()
    private let scroll = UIScrollView()
    private let choices: [String]
    var onResize: (() -> Void)?
    var onEditHours: (() -> Void)?
    var onFinish: ((Bool) -> Void)?

    var isNew: Bool { fixedKey == nil }
    var key: String { fixedKey ?? (keyField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    var value: String { valueField.text ?? "" }
    var canSave: Bool { save.isEnabled }
    var isDirty: Bool { (isNew && !key.isEmpty) || value != original }

    init(key: String?, title: String?, tags: [String: String], choices: [String]) {
        fixedKey = key
        original = key.flatMap { tags[$0] } ?? ""
        existing = tags
        self.choices = choices
        super.init(style: .default, reuseIdentifier: nil)
        selectionStyle = .none

        let fields = UIStackView()
        fields.axis = .vertical
        fields.spacing = 4
        fields.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(fields)
        if let key {
            let label = UILabel()
            label.font = .preferredFont(forTextStyle: .subheadline)
            label.adjustsFontForContentSizeCategory = true
            label.numberOfLines = 0
            label.textColor = .secondaryLabel
            label.text = title.flatMap { $0.lowercased() == key ? nil : "\($0) · \(key)" } ?? key
            fields.addArrangedSubview(label)
        } else {
            configure(keyField, label: "Key")
            keyField.accessibilityIdentifier = "tag.key"
            keyField.returnKeyType = .next
            keyField.autocapitalizationType = .none
            fields.addArrangedSubview(keyField)
        }
        configure(valueField, label: "Value")
        if let key { valueField.placeholder = title ?? key }
        valueField.accessibilityLabel = key.map { "Value for \($0)" } ?? "Value"
        valueField.accessibilityIdentifier = "tag.value"
        valueField.returnKeyType = .done
        valueField.text = original
        updateKeyboard()
        let cancel = UIButton(type: .system)
        for (button, icon, name, commit) in [(cancel, "xmark.circle.fill", "Cancel tag edit", false), (save, "checkmark.circle.fill", "Save tag", true)] {
            button.setImage(UIImage(systemName: icon), for: .normal)
            button.setPreferredSymbolConfiguration(.init(pointSize: 24), forImageIn: .normal)
            let width = button.widthAnchor.constraint(equalToConstant: 44)
            width.priority = UILayoutPriority(999)
            width.isActive = true
            button.accessibilityLabel = name
            button.addAction(UIAction { [weak self] _ in self?.onFinish?(commit) }, for: .touchUpInside)
        }
        cancel.tintColor = .secondaryLabel
        hours.setTitle(" Set hours", for: .normal)
        hours.setImage(UIImage(systemName: "clock"), for: .normal)
        hours.contentHorizontalAlignment = .leading
        hours.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        hours.addAction(UIAction { [weak self] _ in self?.onEditHours?() }, for: .touchUpInside)
        hours.isHidden = true
        let line = UIStackView(arrangedSubviews: [valueField, hours, cancel, save])
        fields.addArrangedSubview(line)
        warning.font = .preferredFont(forTextStyle: .footnote)
        warning.adjustsFontForContentSizeCategory = true
        warning.textColor = .systemRed
        warning.numberOfLines = 0
        fields.addArrangedSubview(warning)

        scroll.showsHorizontalScrollIndicator = false
        scroll.alwaysBounceHorizontal = true
        suggestions.spacing = 6
        suggestions.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(suggestions)
        fields.addArrangedSubview(scroll)
        let height = scroll.heightAnchor.constraint(equalToConstant: 44)
        height.priority = UILayoutPriority(999)
        let margins = contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            fields.topAnchor.constraint(equalTo: margins.topAnchor),
            fields.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            fields.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            fields.bottomAnchor.constraint(equalTo: margins.bottomAnchor),
            suggestions.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            suggestions.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            suggestions.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            suggestions.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            suggestions.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor), height,
        ])
        validate()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func configure(_ field: UITextField, label: String) {
        field.placeholder = label
        field.accessibilityLabel = label
        field.adjustsFontForContentSizeCategory = true
        field.font = .preferredFont(forTextStyle: .body)
        field.autocorrectionType = .no
        field.smartDashesType = .no
        field.smartQuotesType = .no
        field.clearButtonMode = field === keyField ? .whileEditing : .never
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        field.delegate = self
        field.addTarget(self, action: #selector(changed), for: .editingChanged)
    }

    static func keyboard(for key: String) -> UIKeyboardType {
        switch key {
        case "phone", "contact:phone", "fax", "contact:fax", "mobile", "contact:mobile": return .phonePad
        case "website", "url", "contact:website", "image": return .URL
        case "email", "contact:email": return .emailAddress
        case "height", "width", "length", "ele", "building:levels", "maxheight", "maxweight", "capacity", "lanes":
            return .numbersAndPunctuation
        default: return .default
        }
    }

    private func updateKeyboard() {
        valueField.keyboardType = Self.keyboard(for: key)
        valueField.autocapitalizationType = key == "name" || key.hasPrefix("name:") ? .words : .none
    }

    func focus() {
        if isNew && (key.isEmpty || existing[key] != nil) { keyField.becomeFirstResponder() }
        else if !hours.isHidden { onEditHours?() }
        else { valueField.becomeFirstResponder() }
    }

    func validate(showMissing: Bool = false) {
        let duplicate = isNew && existing[key] != nil
        let useSchedule = isNew && !duplicate && key == WeeklyHours.key
        hours.isHidden = !useSchedule
        valueField.isHidden = useSchedule
        save.isHidden = useSchedule
        let missingValue = value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        save.isEnabled = !useSchedule && !duplicate && !key.isEmpty && !missingValue
        let message: String?
        if duplicate { message = "This key already exists. Edit its row instead." }
        else if showMissing && key.isEmpty { message = "Enter a key or cancel this edit." }
        else if showMissing && missingValue && !useSchedule { message = "Enter a value or cancel this edit." }
        else { message = nil }
        if warning.text != message || warning.isHidden != (message == nil) {
            warning.text = message
            warning.isHidden = message == nil
            onResize?()
        }
    }

    @objc private func changed(_ field: UITextField) {
        if field === keyField { updateKeyboard() }
        validate()
        suggest(for: field)
    }

    func textFieldDidBeginEditing(_ textField: UITextField) { suggest(for: textField) }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if textField === keyField && !key.isEmpty { focus() }
        else if canSave { onFinish?(true) }
        else { validate(showMissing: true) }
        return false
    }

    private func suggest(for field: UITextField) {
        let index = AppSettings.settings.catalog?.index
        let values: [String]
        if field === keyField {
            values = index?.suggestKeys(key, excluding: existing) ?? []
        } else if choices.isEmpty {
            values = index?.suggestValues(value, for: key) ?? []
        } else {
            values = Array(choices.filter { $0 != value && (value.isEmpty || $0.localizedCaseInsensitiveContains(value)) }.prefix(8))
        }
        suggestions.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for option in values {
            var config = UIButton.Configuration.tinted()
            config.title = option
            config.cornerStyle = .capsule
            config.buttonSize = .small
            config.titleLineBreakMode = .byTruncatingTail
            let button = UIButton(configuration: config)
            button.addAction(UIAction { [weak self, weak field] _ in
                guard let self, let field else { return }
                field.text = option
                self.changed(field)
                if field === self.keyField { self.focus() }
            }, for: .touchUpInside)
            suggestions.addArrangedSubview(button)
        }
        scroll.contentOffset = .zero
        if scroll.isHidden != values.isEmpty {
            scroll.isHidden = values.isEmpty
            onResize?()
        }
    }
}
