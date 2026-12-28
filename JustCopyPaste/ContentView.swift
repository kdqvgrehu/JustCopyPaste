import SwiftUI
import UIKit

struct SavedLink: Identifiable, Codable, Equatable {
    let id: UUID
    let url: String
    var tagId: UUID?

    init(id: UUID = UUID(), url: String, tagId: UUID? = nil) {
        self.id = id
        self.url = url
        self.tagId = tagId
    }
}

struct CustomTag: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String

    init(id: UUID = UUID(), name: String) {
        self.id = id
        self.name = name
    }
}

struct ContentView: View {
    @AppStorage("savedLinksData") private var savedLinksData: Data = Data()
    @AppStorage("customTagsData") private var customTagsData: Data = Data()
    @AppStorage("showTagPopupOnSave") private var showTagPopupOnSave: Bool = true

    @State private var links: [SavedLink] = []
    @State private var tags: [CustomTag] = []
    @State private var selectedLinkIds: Set<UUID> = []

    @State private var inputText: String = ""
    @State private var feedbackMessage: String?

    @State private var showManageTagsSheet: Bool = false
    @State private var pendingLinkIdsForTag: [UUID] = []
    @State private var showPostSaveTagPopup: Bool = false
    @State private var linkToChangeTag: SavedLink?

    var body: some View {
        NavigationView {
            VStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    TextField("Pega aquí una o varias URL (HTTP/HTTPS)...", text: $inputText, axis: .vertical)
                        .lineLimit(1...4)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .onChange(of: inputText) { newValue in
                            processInput(newValue)
                        }

                    Toggle("Preguntar tag al guardar", isOn: $showTagPopupOnSave)
                        .font(.caption)
                        .tint(.accentColor)
                }
                .padding(.horizontal)

                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Button(allSelected ? "Deseleccionar" : "Seleccionar todas") {
                            toggleSelectAll()
                        }
                        .buttonStyle(.bordered)
                        .disabled(links.isEmpty)

                        Button("Copiar todas") {
                            copyURLs(links.map(\.url))
                        }
                        .buttonStyle(.bordered)
                        .disabled(links.isEmpty)

                        Button("Borrar todas", role: .destructive) {
                            deleteAllLinks()
                        }
                        .buttonStyle(.bordered)
                        .disabled(links.isEmpty)
                    }
                    .font(.caption)

                    if !selectedLinkIds.isEmpty {
                        Button {
                            let selectedURLs = links
                                .filter { selectedLinkIds.contains($0.id) }
                                .map(\.url)
                            copyURLs(selectedURLs)
                        } label: {
                            Text("Copiar seleccionadas (\(selectedLinkIds.count))")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .padding(.horizontal)
                    }
                }

                if let message = feedbackMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundColor(.green)
                        .transition(.opacity)
                }

                List {
                    if links.isEmpty {
                        Text("No hay enlaces guardados.")
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(links) { link in
                            HStack(spacing: 10) {
                                Button {
                                    toggleSelection(for: link.id)
                                } label: {
                                    Image(systemName: selectedLinkIds.contains(link.id) ? "checkmark.square.fill" : "square")
                                        .foregroundColor(selectedLinkIds.contains(link.id) ? .accentColor : .secondary)
                                        .font(.title3)
                                }
                                .buttonStyle(.plain)

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(link.url)
                                        .font(.subheadline)
                                        .lineLimit(2)
                                        .foregroundColor(.primary)

                                    if let tagName = tagName(for: link.tagId) {
                                        Text(tagName)
                                            .font(.caption2)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 2)
                                            .background(Color.accentColor.opacity(0.15))
                                            .foregroundColor(.accentColor)
                                            .cornerRadius(6)
                                    }
                                }

                                Spacer()

                                Menu {
                                    Button {
                                        linkToChangeTag = link
                                    } label: {
                                        Label("Cambiar tag", systemImage: "tag")
                                    }

                                    Button(role: .destructive) {
                                        deleteLink(link.id)
                                    } label: {
                                        Label("Eliminar", systemImage: "trash")
                                    }
                                } label: {
                                    Image(systemName: "ellipsis.circle")
                                        .foregroundColor(.secondary)
                                        .font(.title3)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
                .listStyle(.plain)
            }
            .navigationTitle("JustCopyPaste")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showManageTagsSheet = true
                    } label: {
                        Label("Tags", systemImage: "tag")
                    }
                }
            }
            .onAppear {
                loadData()
            }
            .sheet(isPresented: $showManageTagsSheet) {
                ManageTagsView(tags: $tags, onDeleteTag: handleTagDeleted)
                    .onDisappear { saveTags() }
            }
            .sheet(isPresented: $showPostSaveTagPopup) {
                AssignTagPopupView(
                    tags: $tags,
                    onSelectTag: { tagId in
                        assignTag(tagId, to: pendingLinkIdsForTag)
                        pendingLinkIdsForTag = []
                        showPostSaveTagPopup = false
                    },
                    onDismiss: {
                        pendingLinkIdsForTag = []
                        showPostSaveTagPopup = false
                    },
                    onTagsChanged: { saveTags() }
                )
                .presentationDetents([.medium])
            }
            .sheet(item: $linkToChangeTag) { link in
                AssignTagPopupView(
                    tags: $tags,
                    onSelectTag: { tagId in
                        assignTag(tagId, to: [link.id])
                        linkToChangeTag = nil
                    },
                    onDismiss: {
                        linkToChangeTag = nil
                    },
                    onTagsChanged: { saveTags() }
                )
                .presentationDetents([.medium])
            }
        }
    }

    private var allSelected: Bool {
        !links.isEmpty && selectedLinkIds.count == links.count
    }

    private func processInput(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let extracted = extractHTTPURLs(from: trimmed)
        guard !extracted.isEmpty else { return }

        var newlyAddedIds: [UUID] = []
        for urlString in extracted {
            if !links.contains(where: { $0.url == urlString }) {
                let newLink = SavedLink(url: urlString)
                links.append(newLink)
                newlyAddedIds.append(newLink.id)
            }
        }

        inputText = ""

        if !newlyAddedIds.isEmpty {
            saveLinks()
            if showTagPopupOnSave {
                pendingLinkIdsForTag = newlyAddedIds
                showPostSaveTagPopup = true
            } else {
                showFeedback("Guardado (\(newlyAddedIds.count))")
            }
        } else {
            showFeedback("URL duplicada")
        }
    }

    private func extractHTTPURLs(from text: String) -> [String] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return []
        }
        let range = NSRange(text.startIndex..., in: text)
        let matches = detector.matches(in: text, options: [], range: range)
        var results: [String] = []
        for match in matches {
            if let matchRange = Range(match.range, in: text) {
                let candidate = String(text[matchRange])
                if let url = URL(string: candidate),
                   let scheme = url.scheme?.lowercased(),
                   (scheme == "http" || scheme == "https") {
                    if !results.contains(candidate) {
                        results.append(candidate)
                    }
                }
            }
        }
        return results
    }

    private func toggleSelection(for id: UUID) {
        if selectedLinkIds.contains(id) {
            selectedLinkIds.remove(id)
        } else {
            selectedLinkIds.insert(id)
        }
    }

    private func toggleSelectAll() {
        if allSelected {
            selectedLinkIds.removeAll()
        } else {
            selectedLinkIds = Set(links.map(\.id))
        }
    }

    private func copyURLs(_ urls: [String]) {
        guard !urls.isEmpty else { return }
        UIPasteboard.general.string = urls.joined(separator: "\n")
        showFeedback("Copiadas \(urls.count) URL(s)")
    }

    private func deleteLink(_ id: UUID) {
        links.removeAll { $0.id == id }
        selectedLinkIds.remove(id)
        saveLinks()
    }

    private func deleteAllLinks() {
        links.removeAll()
        selectedLinkIds.removeAll()
        saveLinks()
    }

    private func assignTag(_ tagId: UUID?, to linkIds: [UUID]) {
        for index in links.indices {
            if linkIds.contains(links[index].id) {
                links[index].tagId = tagId
            }
        }
        saveLinks()
    }

    private func handleTagDeleted(_ tagId: UUID) {
        for index in links.indices {
            if links[index].tagId == tagId {
                links[index].tagId = nil
            }
        }
        saveLinks()
    }

    private func tagName(for tagId: UUID?) -> String? {
        guard let tagId else { return nil }
        return tags.first(where: { $0.id == tagId })?.name
    }

    private func showFeedback(_ text: String) {
        withAnimation { feedbackMessage = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            withAnimation { feedbackMessage = nil }
        }
    }

    private func saveLinks() {
        if let data = try? JSONEncoder().encode(links) {
            savedLinksData = data
        }
    }

    private func saveTags() {
        if let data = try? JSONEncoder().encode(tags) {
            customTagsData = data
        }
    }

    private func loadData() {
        if let decodedLinks = try? JSONDecoder().decode([SavedLink].self, from: savedLinksData) {
            links = decodedLinks
        }
        if let decodedTags = try? JSONDecoder().decode([CustomTag].self, from: customTagsData) {
            tags = decodedTags
        }
    }
}

struct ManageTagsView: View {
    @Binding var tags: [CustomTag]
    var onDeleteTag: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var newTagName: String = ""
    @State private var tagToRename: CustomTag?
    @State private var renameText: String = ""

    var body: some View {
        NavigationView {
            VStack {
                HStack {
                    TextField("Nuevo tag...", text: $newTagName)
                        .textFieldStyle(.roundedBorder)
                    Button("Crear") {
                        let trimmed = newTagName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        tags.append(CustomTag(name: trimmed))
                        newTagName = ""
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(newTagName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding()

                List {
                    if tags.isEmpty {
                        Text("No hay tags creados.")
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(tags) { tag in
                            HStack {
                                Text(tag.name)
                                Spacer()
                                Button {
                                    tagToRename = tag
                                    renameText = tag.name
                                } label: {
                                    Image(systemName: "pencil")
                                }
                                .buttonStyle(.borderless)

                                Button(role: .destructive) {
                                    tags.removeAll { $0.id == tag.id }
                                    onDeleteTag(tag.id)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Administrar Tags")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Cerrar") { dismiss() }
                }
            }
            .alert("Renombrar tag", isPresented: Binding(
                get: { tagToRename != nil },
                set: { if !$0 { tagToRename = nil } }
            )) {
                TextField("Nombre del tag", text: $renameText)
                Button("Guardar") {
                    let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let target = tagToRename, !trimmed.isEmpty,
                       let idx = tags.firstIndex(where: { $0.id == target.id }) {
                        tags[idx].name = trimmed
                    }
                    tagToRename = nil
                }
                Button("Cancelar", role: .cancel) { tagToRename = nil }
            }
        }
    }
}

struct AssignTagPopupView: View {
    @Binding var tags: [CustomTag]
    var onSelectTag: (UUID?) -> Void
    var onDismiss: () -> Void
    var onTagsChanged: () -> Void

    @State private var newTagName: String = ""

    var body: some View {
        NavigationView {
            VStack(spacing: 12) {
                if tags.isEmpty {
                    Text("No tienes tags creados aún.")
                        .foregroundColor(.secondary)
                        .padding(.top)
                } else {
                    List {
                        Button("Sin tag") {
                            onSelectTag(nil)
                        }
                        .foregroundColor(.secondary)

                        ForEach(tags) { tag in
                            Button(tag.name) {
                                onSelectTag(tag.id)
                            }
                        }
                    }
                }

                HStack {
                    TextField("Crear nuevo tag...", text: $newTagName)
                        .textFieldStyle(.roundedBorder)
                    Button("Crear y asignar") {
                        let trimmed = newTagName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        let newTag = CustomTag(name: trimmed)
                        tags.append(newTag)
                        onTagsChanged()
                        onSelectTag(newTag.id)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(newTagName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding()
            }
            .navigationTitle("Asignar Tag")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Cerrar") { onDismiss() }
                }
            }
        }
    }
}
