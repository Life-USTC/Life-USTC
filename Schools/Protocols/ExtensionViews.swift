//
//  ExtensionViews.swift
//  Life@USTC
//
//  Created by Tiankai Ma on 2023/7/9.
//

import SwiftUI

struct FeatureWithView: Identifiable {
    let image: String
    let title: String
    let subTitle: String
    let destinationView: () -> any View
    var identifier: String? = nil

    var id: String { identifier ?? title }
}

struct SettingWithView: Identifiable {
    var id = UUID()
    var name: LocalizedStringKey
    var destinationView: () -> any View
    var debugOnly: Bool = false
}
