//
//  Common.swift
//  OsmoTagger
//
//  Created by Аркадий Торвальдс on 19.09.2023.
//

import Foundation

typealias EmptyBlock = () -> Void

@MainActor
public func Log(_ log: String) {
    var logs = AppSettings.settings.logs
    logs.append(log)
    AppSettings.settings.logs = Array(logs.suffix(1000))
}
