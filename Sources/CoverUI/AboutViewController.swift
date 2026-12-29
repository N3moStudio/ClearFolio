import UIKit

/// About ClearFolio screen hosting the discreet lock button entry point.
/// Tap lock -> enter passcode -> reveals the native host app underneath.
/// Long-press lock -> verify passcode -> open hidden cover preferences.
final class AboutViewController: UIViewController {
    private let shell = CoverShellController.shared

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "About ClearFolio"
        view.backgroundColor = .systemGroupedBackground

        let card = UIView()
        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerRadius = 16
        card.translatesAutoresizingMaskIntoConstraints = false

        let icon = UIImageView(image: UIImage(systemName: "doc.viewfinder.fill"))
        icon.tintColor = .systemBlue
        icon.contentMode = .scaleAspectFit
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 56, weight: .regular)

        let nameLabel = UILabel()
        nameLabel.text = "ClearFolio"
        nameLabel.font = .preferredFont(forTextStyle: .title2)
        nameLabel.textColor = .label

        let versionLabel = UILabel()
        versionLabel.text = "Version 1.0.0"
        versionLabel.font = .preferredFont(forTextStyle: .footnote)
        versionLabel.textColor = .secondaryLabel

        let descriptionLabel = UILabel()
        descriptionLabel.text = "Fast, lightweight document scanning powered by Apple VisionKit and PDFKit. Scans remain stored locally on your device."
        descriptionLabel.font = .preferredFont(forTextStyle: .subheadline)
        descriptionLabel.textColor = .secondaryLabel
        descriptionLabel.textAlignment = .center
        descriptionLabel.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [icon, nameLabel, versionLabel, descriptionLabel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 10
        stack.setCustomSpacing(16, after: versionLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false

        card.addSubview(stack)
        view.addSubview(card)

        // Subtle padlock button in the bottom area.
        let lockButton = UIButton(type: .system)
        lockButton.setImage(UIImage(systemName: "lock.fill"), for: .normal)
        lockButton.tintColor = .tertiaryLabel
        lockButton.accessibilityLabel = "Lock"
        lockButton.translatesAutoresizingMaskIntoConstraints = false
        lockButton.addTarget(self, action: #selector(lockButtonTapped), for: .touchUpInside)

        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(lockButtonLongPressed(_:)))
        longPress.minimumPressDuration = 0.65
        lockButton.addGestureRecognizer(longPress)

        view.addSubview(lockButton)

        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            card.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
            card.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 24),

            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 28),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -28),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -20),

            lockButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            lockButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -28),
            lockButton.widthAnchor.constraint(equalToConstant: 44),
            lockButton.heightAnchor.constraint(equalToConstant: 44)
        ])
    }

    @objc private func lockButtonTapped() {
        authenticate(openOptionsInstead: false)
    }

    @objc private func lockButtonLongPressed(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        authenticate(openOptionsInstead: true)
    }

    private func authenticate(openOptionsInstead: Bool) {
        guard shell.passcodeStore.hasPasscode else {
            shell.presentSetPasscodeFlow(from: self, unlockOnSuccess: !openOptionsInstead)
            return
        }

        if shell.lockState.isLockedOut() {
            let seconds = Int(ceil(shell.lockState.remainingLockoutSeconds()))
            let alert = UIAlertController(
                title: "Try Again Later",
                message: "Please wait \(seconds) seconds before trying again.",
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
            return
        }

        let alert = UIAlertController(
            title: openOptionsInstead ? "Options" : "Enter Passcode",
            message: nil,
            preferredStyle: .alert
        )
        alert.addTextField { field in
            field.placeholder = "Passcode"
            field.isSecureTextEntry = true
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: openOptionsInstead ? "Continue" : "Unlock", style: .default) { [weak self] _ in
            guard let self else { return }
            let candidate = alert.textFields?.first?.text ?? ""
            if self.shell.passcodeStore.verify(candidate) {
                if openOptionsInstead {
                    self.shell.presentHiddenOptions(from: self)
                } else {
                    self.shell.unlock()
                }
            } else {
                let delay = self.shell.lockState.registerFailedAttempt()
                let message = delay > 0
                    ? "Too many attempts. Try again in \(Int(delay)) seconds."
                    : "Incorrect passcode."
                let errorAlert = UIAlertController(title: "Denied", message: message, preferredStyle: .alert)
                errorAlert.addAction(UIAlertAction(title: "OK", style: .default))
                self.present(errorAlert, animated: true)
            }
        })
        present(alert, animated: true)
    }
}
