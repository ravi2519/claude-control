import SwiftUI
import AppKit

// MARK: - Pill header: Claude arc + terminal icon

struct CPLogoView: View {
    var isActive: Bool = false

    var color: Color {
        isActive ? Color(red: 0.89, green: 0.50, blue: 0.18) : Color.white.opacity(0.65)
    }

    var body: some View {
        ZStack {
            Circle()
                .trim(from: 0.125, to: 0.875)
                .stroke(color, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                .rotationEffect(.degrees(90))

            Image(systemName: "terminal")
                .font(.system(size: 7, weight: .medium))
                .foregroundColor(color)
        }
        .frame(width: 18, height: 18)
    }
}

// MARK: - Menu bar icon

struct CPMenuBarIcon: View {
    var isActive: Bool

    var color: Color {
        isActive ? Color(red: 0.89, green: 0.50, blue: 0.18) : Color.black
    }

    var body: some View {
        ZStack {
            Circle()
                .trim(from: 0.125, to: 0.875)
                .stroke(color, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                .rotationEffect(.degrees(90))

            Image(systemName: "terminal")
                .font(.system(size: 6, weight: .medium))
                .foregroundColor(color)
        }
        .frame(width: 18, height: 18)
        .background(Color.clear)
    }
}
