import SwiftUI

struct ContentView: View {
    @AppStorage("onboardingComplete") private var onboardingComplete = false
    @State private var packs: [PatientPack] = []
    @State private var selectedPack: PatientPack?
    @State private var loadError: String?
    @State private var voiceQuery: String = ""
    @State private var voiceResponse: String = ""
    private let graph: KnowledgeGraph = KnowledgeGraphLoader.populateGraph(from: "demo_users")
    private lazy var voiceAgent: VoiceAgent = VoiceAgent(graph: graph)

    private let forceOnboardingForDebug = true

    var body: some View {
        NavigationStack {
            VStack {
                // ...existing code...
                Group {
                    if let selectedPack {
                        ImageRuntimeDemoView(pack: selectedPack)
                    } else if !packs.isEmpty {
                        if onboardingComplete && !forceOnboardingForDebug {
                            ImageRuntimeDemoView(pack: packs[0])
                        } else {
                            OnboardingFlowView(packs: packs) { pack in
                                selectedPack = pack
                            }
                        }
                    } else {
                        ProgressView("Loading patient packs...")
                    }
                }
                Divider().padding(.vertical)
                // --- Knowledge Graph Voice Agent Demo ---
                VStack(alignment: .leading, spacing: 12) {
                    Text("Knowledge Graph Voice Agent Demo")
                        .font(.headline)
                    TextField("Ask a question (e.g. 'friends of Alice Smith', 'who likes yoga')", text: $voiceQuery)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                    Button("Ask") {
                        voiceResponse = voiceAgent.respondToQuery(voiceQuery)
                    }
                    .buttonStyle(.borderedProminent)
                    if !voiceResponse.isEmpty {
                        Text("Response: \(voiceResponse)")
                            .padding(.top, 4)
                    }
                }
                .padding()
                .background(Color(.secondarySystemBackground))
                .cornerRadius(10)
                .padding()
            }
        }
        .task {
            do {
                packs = try PackLoader().loadBundledPacks()
            } catch {
                loadError = error.localizedDescription
            }
        }
        .alert("Pack Load Error", isPresented: Binding(
            get: { loadError != nil },
            set: { if !$0 { loadError = nil } }
        )) {
            Button("OK", role: .cancel) {
                loadError = nil
            }
        } message: {
            Text(loadError ?? "Unknown error")
        }
    }
}

#Preview {
    ContentView()
}
