//
//  Muon_Magnetic_MomentApp.swift
//  Muon Magnetic Moment
//
//  Created by David Nishimoto on 11/28/26.
//

import SwiftUI
import CoreData

@main
struct Muon_Magnetic_MomentApp: App {
    let persistenceController = PersistenceController.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(\.managedObjectContext, persistenceController.container.viewContext)
        }
    }
}
