import Foundation
import SwiftUI

// MARK: - Carbs Input View

struct CarbsInputView: View {
    @Binding var navigationPath: NavigationPath
    @State private var carbsAmount: Double = 0.0 // Needs to be Double due to .digitalCrownRotation() stride
    @FocusState private var isCrownFocused: Bool // Manage crown focus

    let state: WatchState

    private var effectiveCarbsLimit: Double {
        Double(truncating: state.maxCarbs as NSNumber)
    }

    var trioBackgroundColor = LinearGradient(
        gradient: Gradient(colors: [Color.bgDarkBlue, Color.bgDarkerDarkBlue]),
        startPoint: .top,
        endPoint: .bottom
    )

    var body: some View {
        let isAmountValid = carbsAmount > 0.0 && carbsAmount <= effectiveCarbsLimit

        // TODO: introduce meal setting fpu enablement to conditional handle FPU
        VStack {
            Spacer()

            HStack {
                // "-" Button
                Button(action: {
                    if carbsAmount > 0 {
                        carbsAmount < 5 ? carbsAmount = 0 : (carbsAmount -= 5)
                    }
                }) {
                    Image(systemName: "minus.circle.fill")
                        .font(.title3)
                        .tint(.orange)
                }
                .buttonStyle(.borderless)
                .disabled(carbsAmount <= 0)

                Spacer()

                // Display the current carb amount
                Text(String(format: "%.0f \(String(localized: "g", comment: "gram of carbs"))", carbsAmount))
                    .fontWeight(.bold)
                    .font(.system(.title2, design: .rounded))
                    .foregroundColor(carbsAmount > 0.0 && carbsAmount >= effectiveCarbsLimit ? .loopRed : .primary)
                    .focusable(true)
                    .focused($isCrownFocused)
                    .digitalCrownRotation(
                        $carbsAmount,
                        from: 0,
                        through: effectiveCarbsLimit,
                        by: 1,
                        sensitivity: .medium,
                        isContinuous: false,
                        isHapticFeedbackEnabled: true
                    )

                Spacer()

                // "+" Button
                Button(action: {
                    carbsAmount = min(effectiveCarbsLimit, carbsAmount + 5)
                }) {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                        .tint(.orange)
                }
                .buttonStyle(.borderless)
                .disabled(carbsAmount >= effectiveCarbsLimit)
            }.padding(.horizontal)

            Text("Carbohydrates")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .padding(.bottom)

            Spacer()

            if carbsAmount > 0.0 && carbsAmount >= effectiveCarbsLimit {
                Text("Carbs Limit Reached!")
                    .font(.footnote)
                    .foregroundColor(.loopRed)
            }

            // The carbs are sent with the bolus, or from the bolus screen when no insulin is wanted
            Button(String(localized: "Bolus", comment: "Button Label to Proceed to Bolus on Watch")) {
                state.beginMealBolus(carbs: Int(min(carbsAmount, effectiveCarbsLimit)))
                navigationPath.append(NavigationDestinations.bolusInput)
            }
            .buttonStyle(.bordered)
            .tint(.orange)
            .disabled(!isAmountValid)

            Button(String(localized: "Carbs Only", comment: "Button Label to Log Carbs without a Bolus on Watch")) {
                state.sendCarbsEntry(Int(min(carbsAmount, effectiveCarbsLimit)))
                navigationPath.append(NavigationDestinations.acknowledgmentPending)
            }
            .buttonStyle(.borderless)
            .font(.footnote)
            .foregroundStyle(isAmountValid ? Color.orange : Color.secondary)
            .padding(.top, 6) // apart from Bolus, so neither is tapped by mistake
            .disabled(!isAmountValid)
        }
        .background(trioBackgroundColor)
        // The entry's 2 min clock restarts whenever the user touches it
        .onAppear { state.markEntryEdited() }
        .onChange(of: carbsAmount) { state.markEntryEdited() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Image(systemName: "fork.knife")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 14, height: 14)
                    .padding()
                    .background(Color.orange)
                    .foregroundStyle(.white)
                    .clipShape(Circle())
            }
        }
    }
}
