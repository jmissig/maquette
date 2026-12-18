import Foundation
import SwiftUI

struct LightingControls: View {
    @Binding var sunlight: Sunlight
    let editTime: (Bool) -> Void
    let registered: Bool
    let error: String?
    @State private var presented = false

    private var symbol: String {
        switch sunlight.mode {
        case .overcast: "cloud"
        case .summer: "sun.max"
        case .winter: "snowflake"
        }
    }

    private var clock: String {
        // Display a wall clock, without converting through the viewer’s time zone.
        let time = Date(timeIntervalSince1970: Double(sunlight.minute * 60))
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = .gmt
        return time.formatted(style)
    }

    var body: some View {
        Button("Lighting", systemImage: symbol) { presented.toggle() }
            .help("Lighting")
            .popover(isPresented: $presented) {
                VStack(alignment: .leading, spacing: 16) {
                    Picker("Lighting", selection: $sunlight.mode) {
                        Text("Overcast").tag(Sunlight.Mode.overcast)
                        Text("Summer").tag(Sunlight.Mode.summer)
                        Text("Winter").tag(Sunlight.Mode.winter)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    if sunlight.mode != .overcast {
                        LabeledContent(registered ? "Site time" : "Approximate time") {
                            Text(clock).monospacedDigit()
                        }
                        Slider(value: $sunlight.fraction, in: 0...1) {
                            Text("Time of day")
                        } minimumValueLabel: {
                            Image(systemName: "sunrise")
                        } maximumValueLabel: {
                            Image(systemName: "sunset")
                        } onEditingChanged: { editing in
                            editTime(editing)
                        }
                        .accessibilityValue(clock)
                        .onDisappear { editTime(false) }
                        if !registered {
                            Text("Illustrative sun path. This model has no solar table.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    if let error { Text(error) }
                }
                .padding()
                .frame(idealWidth: 340)
                .presentationCompactAdaptation(.popover)
            }
    }
}
