//
//  AppSettings.swift
//  OSM editor
//
//  Created by Arkadiy on 11.11.2022.
//

import GLMap
import UIKit

//  Singleton for storing app settings
@MainActor
final class AppSettings: NSObject {
    static let settings = AppSettings()
    
    let drafts = DraftStore(directory: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0])
    var serverChanged: EmptyBlock?
    var frameVisibilityChanged: EmptyBlock?

    override init() {
        super.init()
        if let data = try? Data(contentsOf: logsURL),
           let previous = try? JSONDecoder().decode([String].self, from: data) {
            logs = Array(previous.suffix(1000))
        }
    }

    // Closure that is called in the MapClient class to display or delete a vector object
    var showVectorObjectClosure: ((GLMapVectorObject?) -> Void)?
    
    // A vector object is written to this variable, which must be displayed on the map at the time of editing (the editStyle style is yellow).
    // When opening EditObjectVC, a vector object is written, and through a variable is passed to mapClient, which adds and deletes the object
    var editableObject: GLMapVectorObject? {
        didSet {
            showVectorObjectClosure?(editableObject)
        }
    }
    
    // MARK: MAIN SCREEN SETTINGS

    //  The variable into which the last MapView bbox is saved
    var lastBbox: GLMapBBox? {
        get {
            let orX = UserDefaults.standard.double(forKey: "bboxOrX")
            let orY = UserDefaults.standard.double(forKey: "bboxOrY")
            let sizeX = UserDefaults.standard.double(forKey: "bboxSizeX")
            let sizeY = UserDefaults.standard.double(forKey: "bboxSizeY")
            if orX != 0 && orY != 0 && sizeX != 0 && sizeY != 0 {
                let origin = GLMapPoint(x: orX, y: orY)
                let size = GLMapPoint(x: sizeX, y: sizeY)
                let bbox = GLMapBBox(origin: origin, size: size)
                return bbox
            } else {
                return nil
            }
        }
        set {
            let newBbox = newValue ?? GLMapBBox.empty
            UserDefaults.standard.set(newBbox.origin.x, forKey: "bboxOrX")
            UserDefaults.standard.set(newBbox.origin.y, forKey: "bboxOrY")
            UserDefaults.standard.set(newBbox.size.x, forKey: "bboxSizeX")
            UserDefaults.standard.set(newBbox.size.y, forKey: "bboxSizeY")
        }
    }
    
    // Called when the user changes the display or hide settings for zoom buttons.
    var showMapButtonsClosure: ((Bool) -> Void)?
    // Variable for displaying navigation buttons on MapVC
    var mapButtonsIsHidden: Bool {
        get {
            let value = UserDefaults.standard.bool(forKey: "mapButtonsIsHidden")
            return value
        }
        set {
            UserDefaults.standard.set(newValue, forKey: "mapButtonsIsHidden")
            showMapButtonsClosure?(newValue)
        }
    }

    // Variable for displaying the border of loaded data.
    var sourceFrameisHidden: Bool {
        get {
            let value = UserDefaults.standard.bool(forKey: "sourceFrameisHidden")
            return value
        }
        set {
            UserDefaults.standard.set(newValue, forKey: "sourceFrameisHidden")
            frameVisibilityChanged?()
        }
    }
    
    // MARK: OSM VARIABLES

    //  Specifies which server to work with - working or test
    var isDevServer: Bool {
        get {
            UserDefaults.standard.bool(forKey: "isDevServer")
        }
        set {
            guard newValue != isDevServer, drafts.changes.isEmpty, drafts.readError == nil else { return }
            UserDefaults.standard.set(newValue, forKey: "isDevServer")
            serverChanged?()
        }
    }
    
    var server: String {
        if isDevServer {
            return "https://master.apis.dev.openstreetmap.org"
        } else {
            return "https://api.openstreetmap.org"
        }
    }
    
    var authServer: String {
        if isDevServer {
            return "https://master.apis.dev.openstreetmap.org"
        } else {
            return "https://www.openstreetmap.org"
        }
    }
    
    private let tokens = TokenStore(service: Bundle.main.bundleIdentifier ?? "OsmoTagger", defaults: .standard)
    private var tokenKey: String { isDevServer ? "dev_access_token" : "access_token" }

    var token: String? {
        get throws { try tokens.read(tokenKey) }
    }

    func setToken(_ token: String?) throws {
        try tokens.write(token, for: tokenKey)
        if token == nil { userName = nil }
    }

    private var nameKey: String { isDevServer ? "dev_userName" : "userName" }

    var userName: String? {
        get { UserDefaults.standard.string(forKey: nameKey) }
        set { UserDefaults.standard.set(newValue, forKey: nameKey) }
    }

    var mapAPIKey: String {
        Bundle.main.infoDictionary?["GLMAP_API_KEY"] as? String ?? ""
    }

    var clientID: String {
        Bundle.main.infoDictionary?[isDevServer ? "OSM_DEV_CLIENT_ID" : "OSM_CLIENT_ID"] as? String ?? ""
    }

    var clientSecret: String {
        Bundle.main.infoDictionary?[isDevServer ? "OSM_DEV_CLIENT_SECRET" : "OSM_CLIENT_SECRET"] as? String ?? ""
    }

    //  Gives a unique id that is applied to the created objects.
    var nextID: Int {
        var number = min(-1, UserDefaults.standard.integer(forKey: "nextNodeID"))
        while drafts.changes[OSMObjectID(kind: .node, number: number)] != nil {
            number -= 1
        }
        UserDefaults.standard.set(number - 1, forKey: "nextNodeID")
        return number
    }
    
    // MARK: PRESETS

    var catalog: PresetCatalog?
    var presetLoadingFailed = false
    var categories: [Category] { catalog?.categories ?? [] }
    var chunks: [String: [ItemElements]] { catalog?.chunks ?? [:] }

    // MARK: LOGS

    private let logsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("logs.data")
    var logs: [String] = [] {
        didSet {
            do {
                let data = try JSONEncoder().encode(logs)
                try data.write(to: logsURL, options: .atomic)
            } catch {
                Alert.showAlert("Error write logs: \(error)")
            }
        }
    }
}
