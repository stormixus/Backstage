import SwiftUI

public extension View {
    func panel() -> some View {
        background(.background.secondary, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(.quaternary))
    }
}

