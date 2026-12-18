import GLMap
import GLMapCore
import UIKit

final class MapViewController: UIViewController {
    private let mapClient = MapClient()
    private let screenManager = ScreenManager()
    private let settings = AppSettings.settings
    private let mapView = GLMapView()
    private let statusBackdrop = UIView()
    private let statusFade = CAGradientLayer()
    private let locationManager = CLLocationManager()
    private let userLocation: GLMapUserLocation? = {
        guard let path = Bundle.main.path(forResource: "circle_location", ofType: "svg"),
              let image = GLMapVectorImageFactory.shared.image(fromSvg: path) else {
            return GLMapUserLocation(drawOrder: 100)
        }
        return GLMapUserLocation(drawOrder: 100, locationImage: image, movementImage: image)
    }()
    private let editLayer = GLMapVectorLayer(drawOrder: 4)
    private let zoomButtons = MapZoomButtonsView()
    private let downloadButton = MapButton(icon: "arrow.down.circle.fill", label: "Load area", title: "Load area")
    private let savedButton = SavedObjectButton()
    private let locationButton = MapButton(icon: "location.fill", label: "My location")
    private let pointButton = MapButton(icon: "mappin.and.ellipse", label: "Add point", title: "Add point", primary: true)
    private let cancelButton = MapButton(icon: "xmark", label: "Cancel placement")
    private let crosshair = UIImageView(image: UIImage(systemName: "plus.circle.fill"))
    private let pointActions = UIStackView()
    private var sheetOffset: CGFloat = 0
    private var downloadTask: Task<Void, Never>?
    private var isPlacing = false
    private var locateWhenReady = false
    private var hasPositionedMap = false

    override func viewDidLoad() {
        super.viewDidLoad()
        mapClient.delegate = self
        GLMapManager.shared.tileDownloadingAllowed = !settings.mapAPIKey.isEmpty
        mapView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(mapView)
        // On iPad the map extends unobstructed behind the status bar.
        if traitCollection.userInterfaceIdiom == .phone {
            statusBackdrop.backgroundColor = .systemBackground
            statusBackdrop.isUserInteractionEnabled = false
            statusFade.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
            statusFade.locations = [0, 0.55, 1]
            statusBackdrop.layer.mask = statusFade
            view.addSubview(statusBackdrop)
        }
        let trailing = mapView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        // Keep the map usable if an iPad window is narrowed with a sidebar open.
        trailing.priority = .defaultHigh
        NSLayoutConstraint.activate([
            mapView.widthAnchor.constraint(greaterThanOrEqualToConstant: 320),
            mapView.topAnchor.constraint(equalTo: view.topAnchor),
            mapView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            mapView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            trailing,
        ])
        userLocation?.add(toMap: mapView)
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        mapView.tapGestureBlock = { [weak self] gesture in
            guard let self else { return }
            self.selectObject(at: gesture.location(in: self.mapView))
        }
        var sidebarEdge: NSLayoutConstraint?
        screenManager.moveLeftClosure = { [weak self] sidebar in
            guard let self else { return }
            // Shrink the sidebar before allowing it to cover the map in a narrow window.
            sidebarEdge = self.mapView.trailingAnchor.constraint(equalTo: sidebar.leadingAnchor)
            sidebarEdge?.priority = UILayoutPriority(900)
            sidebarEdge?.isActive = true
        }
        screenManager.moveRightClosure = {
            sidebarEdge?.isActive = false
            sidebarEdge = nil
        }
        screenManager.moveUpClosure = { [weak self] in self?.setSheetVisible(true) }
        screenManager.moveDownClosure = { [weak self] in self?.setSheetVisible(false) }
        screenManager.removeTappedObjectsClosure = { [weak self] in
            guard let self else { return }
            self.mapView.remove(self.mapClient.tappedLayer)
        }
        settings.showVectorObjectClosure = { [weak self] in self?.highlight($0) }
        settings.drafts.onChange = { [weak self] in
            guard let self else { return }
            self.savedButton.update(count: self.settings.drafts.changes.count)
            self.mapClient.showSavedObjects()
        }
        settings.serverChanged = { [weak self] in self?.clearSource() }
        setupControls()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if sheetOffset != 0, sheetOffset != mapView.bounds.height / 4 {
            setSheetVisible(true)
        }
        guard statusBackdrop.superview != nil else { return }
        let top = view.safeAreaInsets.top
        statusBackdrop.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: top > 0 ? top + 16 : 0)
        statusFade.frame = statusBackdrop.bounds
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !hasPositionedMap else { return }
        hasPositionedMap = true
        if let bbox = settings.lastBbox {
            mapView.mapCenter = bbox.center
            mapView.mapScale = mapView.mapScale(for: bbox)
        } else if let location = locationManager.location {
            mapView.mapGeoCenter = GLMapGeoPoint(lat: location.coordinate.latitude, lon: location.coordinate.longitude)
            mapView.mapZoomLevel = 15
        }
        mapView.mapDidMoveBlock = { [weak self] bbox in
            guard let self else { return }
            let angle = CGFloat(self.mapView.mapAngle) * .pi / 180
            self.zoomButtons.angleButton.imageView?.transform = CGAffineTransform(rotationAngle: -angle)
            if self.screenManager.navController == nil { self.settings.lastBbox = bbox }
            self.updateControls()
        }
        mapClient.showSavedObjects()
        updateControls()
        if let error = settings.drafts.readError {
            showAction(message: "Could not read saved changes. The files have been preserved. \(error.localizedDescription)", addAlerts: [])
        }
    }

    private func setupControls() {
        let settingsButton = MapButton(icon: "gearshape.fill", label: "Settings")
        settingsButton.addTarget(self, action: #selector(openSettings), for: .touchUpInside)
        savedButton.addTarget(self, action: #selector(openChanges), for: .touchUpInside)
        downloadButton.addTarget(self, action: #selector(loadArea), for: .touchUpInside)
        locationButton.addTarget(self, action: #selector(locate), for: .touchUpInside)
        pointButton.addTarget(self, action: #selector(addPoint), for: .touchUpInside)
        cancelButton.addTarget(self, action: #selector(cancelPlacement), for: .touchUpInside)
        zoomButtons.plusButton.addTarget(self, action: #selector(tapPlusButton), for: .touchUpInside)
        zoomButtons.minusButton.addTarget(self, action: #selector(tapMinusButton), for: .touchUpInside)
        zoomButtons.angleButton.addTarget(self, action: #selector(resetNorth), for: .touchUpInside)

        crosshair.preferredSymbolConfiguration = .init(pointSize: 28, weight: .semibold)
        crosshair.image = crosshair.image?.applyingSymbolConfiguration(.init(paletteColors: [.white, .systemBlue]))
        crosshair.layer.shadowOpacity = 0.3
        crosshair.layer.shadowRadius = 3
        crosshair.layer.shadowOffset = .zero
        crosshair.translatesAutoresizingMaskIntoConstraints = false
        pointActions.spacing = 10
        pointActions.translatesAutoresizingMaskIntoConstraints = false
        pointActions.addArrangedSubview(cancelButton)
        pointActions.addArrangedSubview(pointButton)
        [settingsButton, downloadButton, savedButton, locationButton, zoomButtons, crosshair, pointActions].forEach(view.addSubview)
        let safe = mapView.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            settingsButton.topAnchor.constraint(equalTo: safe.topAnchor, constant: 12),
            settingsButton.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 16),
            savedButton.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -16),
            savedButton.centerYAnchor.constraint(equalTo: settingsButton.centerYAnchor),
            downloadButton.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            downloadButton.centerYAnchor.constraint(equalTo: settingsButton.centerYAnchor),
            downloadButton.leadingAnchor.constraint(greaterThanOrEqualTo: settingsButton.trailingAnchor, constant: 8),
            downloadButton.trailingAnchor.constraint(lessThanOrEqualTo: savedButton.leadingAnchor, constant: -8),
            zoomButtons.topAnchor.constraint(equalTo: savedButton.bottomAnchor, constant: 16),
            zoomButtons.trailingAnchor.constraint(equalTo: savedButton.trailingAnchor),
            locationButton.leadingAnchor.constraint(equalTo: settingsButton.leadingAnchor),
            locationButton.topAnchor.constraint(equalTo: settingsButton.bottomAnchor, constant: 16),
            crosshair.centerXAnchor.constraint(equalTo: mapView.centerXAnchor),
            crosshair.centerYAnchor.constraint(equalTo: mapView.centerYAnchor),
            pointActions.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            pointActions.leadingAnchor.constraint(greaterThanOrEqualTo: safe.leadingAnchor, constant: 16),
            pointActions.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -30),
        ])
        updateControls()
    }

    // GLMap 2.3.1 applies a custom mapOrigin to tiles and markers but not to vector
    // outlines. Keep the renderer centered and pan all layers together instead.
    private var focusOffset: GLMapPoint {
        guard sheetOffset != 0 else { return .zero }
        return mapView.makeMapPoint(fromDisplayDelta: CGPoint(x: 0, y: sheetOffset),
                                    andMapScale: mapView.mapScale, andMapAngle: mapView.mapAngle)
    }

    private var mapFocus: GLMapPoint {
        get {
            let offset = focusOffset
            return mapView.mapCenter.add(x: -offset.x, y: -offset.y)
        }
        set {
            let offset = focusOffset
            mapView.mapCenter = newValue.add(x: offset.x, y: offset.y)
        }
    }

    private func keepingFocus(_ change: () -> Void) {
        let focus = mapFocus
        mapView.animate { animation in
            animation.duration = 0.3
            change()
            self.mapFocus = focus
        }
    }

    private func setSheetVisible(_ visible: Bool) {
        pointActions.isHidden = visible
        keepingFocus { sheetOffset = visible ? mapView.bounds.height / 4 : 0 }
    }

    private func highlight(_ vector: GLMapVectorObject?) {
        mapView.remove(editLayer)
        guard let vector else { return }
        editLayer.setVectorObject(vector, with: MapStyles.editStyle, completion: nil)
        mapView.add(editLayer)
        let size = CGSize(width: mapView.bounds.width * 0.92, height: mapView.bounds.height / 2.2)
        let fit = mapView.mapScale(for: vector.bbox, viewSize: size)
        mapView.animate { animation in
            animation.duration = 0.3
            if self.mapView.mapZoomLevel < 17 { self.mapView.mapZoomLevel = 18 }
            if fit.isFinite && fit > 0 { self.mapView.mapScale = min(self.mapView.mapScale, fit) }
            self.mapFocus = vector.bbox.center
        }
    }

    private var hasData: Bool { mapClient.area?.contains(GLMapGeoPoint(point: mapFocus)) == true }

    private func updateControls() {
        let loading = !downloadButton.isEnabled
        let loaded = hasData
        let loadTitle = loading ? "Loading…" : loaded ? "Reload area" : "Load area"
        if downloadButton.configuration?.title != loadTitle {
            downloadButton.configuration?.title = loadTitle
            downloadButton.configuration?.image = loaded
                ? UIImage(systemName: "checkmark.circle.fill")?.withTintColor(.systemGreen, renderingMode: .alwaysOriginal)
                : UIImage(systemName: "arrow.down.circle.fill")
            downloadButton.accessibilityLabel = loadTitle
        }
        crosshair.isHidden = !isPlacing
        cancelButton.isHidden = !isPlacing
        let title: String
        let icon: String
        if !isPlacing {
            (title, icon) = ("Add point", "mappin.and.ellipse")
        } else if mapView.mapZoomLevel <= 16 {
            (title, icon) = ("Zoom in", "plus.magnifyingglass")
        } else if !loaded {
            (title, icon) = ("Load area", "arrow.down.circle")
        } else {
            (title, icon) = ("Place point", "checkmark")
        }
        pointButton.isEnabled = !loading
        if pointButton.configuration?.title != title {
            pointButton.configuration?.title = title
            pointButton.configuration?.image = UIImage(systemName: icon)
            pointButton.accessibilityLabel = title
        }
        pointButton.accessibilityHint = isPlacing ? "Move the map to position the point under the crosshair." : nil
    }

    @objc private func openSettings() {
        guard !settings.drafts.isPublishing else { return }
        cancelPlacement()
        screenManager.openSettings(parent: self)
    }

    @objc private func openChanges() {
        guard !settings.drafts.isPublishing else { return }
        cancelPlacement()
        screenManager.openSavedNodesVC(parent: self)
    }

    @objc private func loadArea() {
        guard downloadTask == nil else { return }
        let center = GLMapGeoPoint(point: mapFocus)
        downloadTask = Task {
            defer { if !Task.isCancelled { downloadTask = nil } }
            do {
                try await mapClient.download(around: center)
            } catch {
                if !Task.isCancelled { Alert.showAlert(error.localizedDescription) }
            }
        }
    }

    private func clearSource() {
        downloadTask?.cancel()
        downloadTask = nil
        mapClient.clearSource()
    }

    @objc private func cancelPlacement() {
        isPlacing = false
        updateControls()
    }

    @objc private func addPoint() {
        guard !settings.drafts.isPublishing else { return }
        if !isPlacing {
            isPlacing = true
            updateControls()
            return
        }
        if mapView.mapZoomLevel <= 16 {
            mapView.animate { _ in self.mapView.mapZoomLevel = 18 }
            return
        }
        let target = CGPoint(x: mapView.bounds.midX, y: mapView.bounds.midY)
        let position = mapView.makeGeoPoint(fromDisplay: target)
        guard mapClient.area?.contains(position) == true else {
            loadArea()
            return
        }
        let vector = GLMapVectorPoint(GLMapPoint(geoPoint: position))
        let object = OSMAnyObject(type: .node, id: settings.nextID, version: 0, changeset: 0,
                                  lat: position.lat, lon: position.lon, tag: [], nd: [], nodes: [:], members: [], vector: vector)
        cancelPlacement()
        screenManager.editObject(parent: self, object: object)
    }

    private func selectObject(at point: CGPoint) {
        guard !isPlacing, !settings.drafts.isPublishing else { return }
        let objects = mapClient.objects(at: point, in: mapView.state)
        guard let first = objects.first else { return }
        if objects.count == 1 {
            screenManager.editObject(parent: self, object: first)
        } else {
            let center = mapView.makeMapPoint(fromDisplay: point)
            mapView.animate { _ in self.mapFocus = center }
            screenManager.openSelectObjectVC(parent: self, objects: objects)
        }
    }

    @objc private func tapPlusButton() { keepingFocus { mapView.mapZoomLevel += 1 } }
    @objc private func tapMinusButton() { keepingFocus { mapView.mapZoomLevel -= 1 } }
    @objc private func resetNorth() { keepingFocus { mapView.mapAngle = 0 } }

    override var keyCommands: [UIKeyCommand]? {
        #if targetEnvironment(macCatalyst)
            let left = UIKeyCommand(input: UIKeyCommand.inputLeftArrow, modifierFlags: [], action: #selector(moveLeft))
            left.wantsPriorityOverSystemBehavior = true
            let right = UIKeyCommand(input: UIKeyCommand.inputRightArrow, modifierFlags: [], action: #selector(moveRight))
            right.wantsPriorityOverSystemBehavior = true
            let up = UIKeyCommand(input: UIKeyCommand.inputUpArrow, modifierFlags: [], action: #selector(moveUp))
            up.wantsPriorityOverSystemBehavior = true
            let down = UIKeyCommand(input: UIKeyCommand.inputDownArrow, modifierFlags: [], action: #selector(moveDown))
            down.wantsPriorityOverSystemBehavior = true
            return [
                UIKeyCommand(input: "=", modifierFlags: [], action: #selector(tapPlusButton)),
                UIKeyCommand(input: "-", modifierFlags: [], action: #selector(tapMinusButton)),
                left, right, up, down,
            ]
        #else
            return nil
        #endif
    }
    
    @objc private func moveLeft() {
        moveMap(CGPoint(x: 40, y: 0))
    }
    
    @objc private func moveRight() {
        moveMap(CGPoint(x: -40, y: 0))
    }
    
    @objc private func moveUp() {
        moveMap(CGPoint(x: 0, y: 40))
    }
    
    @objc private func moveDown() {
        moveMap(CGPoint(x: 0, y: -40))
    }
    
    private func moveMap(_ delta: CGPoint) {
        var center = mapView.makeDisplayPoint(from: mapView.mapCenter)
        center.x -= delta.x
        center.y -= delta.y
        mapView.animate { anim in
            anim.transition = .easeOut
            mapView.mapCenter = mapView.makeMapPoint(fromDisplay: center)
        }
    }
}

extension MapViewController: MapClientProtocol, UpdateSourceDataProtocol {
    func addDrawble(layer: GLMapDrawable) { mapView.add(layer) }
    func removeDrawble(layer: GLMapDrawable) { mapView.remove(layer) }

    func startDownload() {
        downloadButton.isEnabled = false
        downloadButton.configuration?.showsActivityIndicator = true
        updateControls()
    }

    func endDownload() {
        downloadButton.isEnabled = true
        downloadButton.configuration?.showsActivityIndicator = false
        updateControls()
    }

    func updateSourceData() {
        clearSource()
        loadArea()
    }
}

extension MapViewController: CLLocationManagerDelegate {
    @objc private func locate() {
        switch locationManager.authorizationStatus {
        case .notDetermined:
            locateWhenReady = true
            locationManager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            if let location = locationManager.location {
                center(on: location)
            } else {
                locateWhenReady = true
                locationManager.startUpdatingLocation()
            }
        default:
            let action = UIAlertAction(title: "Settings", style: .default) { _ in
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            showAction(message: "Allow location access in Settings to find your position.",
                       addAlerts: [action, UIAlertAction(title: "Cancel", style: .cancel)])
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            manager.startUpdatingLocation()
        case .denied, .restricted:
            manager.stopUpdatingLocation()
            locateWhenReady = false
        default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        userLocation?.locationManager(manager, didUpdateLocations: locations)
        if locateWhenReady, let last = locations.last { center(on: last) }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard locateWhenReady else { return }
        locateWhenReady = false
        Alert.showAlert(error.localizedDescription)
    }

    private func center(on location: CLLocation) {
        locateWhenReady = false
        mapView.animate { animation in
            animation.flyToMode = .enabled
            self.mapView.mapZoomLevel = max(17, self.mapView.mapZoomLevel)
            self.mapFocus = GLMapPoint(lat: location.coordinate.latitude, lon: location.coordinate.longitude)
        }
    }
}
