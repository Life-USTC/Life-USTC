//
//  LegalPage.swift
//  Life@USTC
//
//  Created by Tiankai Ma on 2023/2/1.
//

import SwiftUI

struct LegalPage: View {
    private static let libraries = [
        "FeedKit", "Fuzi", "KeychainAccess", "Oklch", "Reeeed", "SwiftSoup", "SwiftyJSON",
    ]

    var body: some View {
        List {
            Section("Open-source libraries") {
                ForEach(Self.libraries, id: \.self) { library in
                    Text(verbatim: library)
                }
            }
            Section("Additional thanks") {
                Text(verbatim: "Introspect")
                Text(verbatim: "SwiftFormat")
            }
        }
        .navigationTitle("Legal")
    }
}
