import SwiftUI

struct ContentView: View {
    @ObservedObject var viewModel: MantraPlayerViewModel
    @State private var showingDocumentPicker = false
    @State private var showingBgmPicker = false
    @State private var showingResetConfirmation = false

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Current Mantra")
                            .font(.headline)
                        Text(viewModel.audioDisplayName ?? "No mantra selected")
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Background Music (optional)")
                            .font(.headline)
                        Text(viewModel.bgmDisplayName ?? "No BGM selected")
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("BGM volume")
                            .font(.headline)

                        HStack(spacing: 12) {
                            Text("0%")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            Slider(
                                value: Binding(
                                    get: { Double(viewModel.bgmVolume) },
                                    set: { viewModel.setBgmVolume(Float($0)) }
                                ),
                                in: 0...1
                            )

                            Text("100%")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Text("Current: \(Int(viewModel.bgmVolume * 100))%")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Button(action: viewModel.togglePlayback) {
                        Text(viewModel.isPlaying ? "⏸ Pause" : "▶︎ Play")
                            .font(.system(size: 22, weight: .bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(viewModel.hasAudio ? Color.accentColor : Color.gray.opacity(0.3))
                            .foregroundColor(.white)
                            .cornerRadius(14)
                    }
                    .disabled(!viewModel.hasAudio)
                    .opacity(viewModel.hasAudio ? 1 : 0.6)

                    VStack(spacing: 8) {
                        Text("Completed plays")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text("\(viewModel.playCount)")
                            .font(.system(size: 32, weight: .semibold))
                            .monospacedDigit()
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Signing expiry")
                            .font(.headline)

                        Text(viewModel.signingExpiryText)
                            .font(.body)
                            .foregroundStyle(viewModel.isSigningExpiryWarning ? .red : .secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    HStack(spacing: 12) {
                        Button(role: .destructive) {
                            showingResetConfirmation = true
                        } label: {
                            Text("Reset count")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.bordered)
                        .disabled(viewModel.playCount == 0)

                        Button {
                            showingDocumentPicker = true
                        } label: {
                            Text(viewModel.hasAudio ? "Change audio" : "Select audio from Files")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    HStack(spacing: 12) {
                        Button {
                            showingBgmPicker = true
                        } label: {
                            Text(viewModel.bgmDisplayName == nil ? "Select BGM from Files" : "Change BGM")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.bordered)

                        Button(role: .destructive) {
                            viewModel.clearBgm()
                        } label: {
                            Text("Clear BGM")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.bordered)
                        .disabled(viewModel.bgmDisplayName == nil)
                    }
                }
                .padding()
                .padding(.bottom, 12)
            }
            .navigationTitle("Mantra Player")
        }
        .sheet(isPresented: $showingDocumentPicker) {
            AudioDocumentPicker { url in
                viewModel.handlePickedFile(url)
            }
        }
        .sheet(isPresented: $showingBgmPicker) {
            AudioDocumentPicker { url in
                viewModel.handlePickedBgmFile(url)
            }
        }
        .alert("Notice", isPresented: $viewModel.isAlertPresented, actions: {
            Button("OK", role: .cancel) {
                viewModel.dismissAlert()
            }
        }, message: {
            Text(viewModel.alertMessage ?? "")
        })
        .confirmationDialog(
            "Reset play count to 0?",
            isPresented: $showingResetConfirmation,
            titleVisibility: .visible
        ) {
            Button("Reset", role: .destructive) {
                viewModel.resetCount()
            }
            Button("Cancel", role: .cancel) { }
        }
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView(viewModel: MantraPlayerViewModel())
    }
}
