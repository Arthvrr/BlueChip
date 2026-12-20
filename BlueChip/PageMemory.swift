//
//  PageMemory.swift
//  BlueChip
//
//  Mémoire de navigation par page : position de défilement.
//  Les pages sont recréées à chaque changement d'onglet (switch dans ContentView) :
//  cette mémoire, gardée en RAM le temps de la session, permet de retrouver la page
//  à la même hauteur.
//

import SwiftUI

@MainActor
final class PageMemory {
    static let shared = PageMemory()

    /// Décalage vertical du défilement principal de chaque page
    var scrollOffsets: [AppTab: CGFloat] = [:]

    /// Appelé au changement de portefeuille : les positions d'un autre portefeuille n'ont plus de sens
    func reset() {
        scrollOffsets.removeAll()
    }
}

// MARK: - Défilement

private struct RememberScrollModifier: ViewModifier {
    let tab: AppTab
    @State private var position = ScrollPosition(edge: .top)
    @State private var restored = false

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, newOffset in
                // Tant que la restauration n'est pas finie, le défilement à 0 de l'ouverture ne doit pas écraser la valeur gardée
                guard restored else { return }
                PageMemory.shared.scrollOffsets[tab] = max(0, newOffset)
            }
            .onAppear(perform: restore)
    }

    private func restore() {
        guard let offset = PageMemory.shared.scrollOffsets[tab], offset > 1 else {
            restored = true
            return
        }
        DispatchQueue.main.async {
            position.scrollTo(y: offset)
            // Second passage : les graphiques et tableaux ont alors leur hauteur définitive
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                position.scrollTo(y: offset)
                restored = true
            }
        }
    }
}

extension View {
    /// À placer directement sur le ScrollView principal d'une page.
    func rememberScroll(tab: AppTab) -> some View {
        modifier(RememberScrollModifier(tab: tab))
    }
}
