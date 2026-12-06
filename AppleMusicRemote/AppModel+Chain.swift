import SwiftUI

/// '이어서 재생 예정' 항목: 지금 재생 중인 엔진과 다른 엔진의 곡. 사용자는 곡이 어디서 오는지 구분하지 않고
/// 그냥 대기열에 더하고 뺀다 — 현재 대기열이 끝나면 아이패드가 알아서 다른 엔진으로 이어 재생한다(곡 사이는 끊긴다).
struct PendingItem: Identifiable {
    let id = UUID()
    var file: FWRemoteQueueTrack?   // 외장하드 파일 곡
    var entry: QueueEntry?          // Apple Music 곡

    init(file: FWRemoteQueueTrack) { self.file = file }
    init(entry: QueueEntry) { self.entry = entry }

    var title: String { file?.title ?? entry?.title ?? "" }
    var subtitle: String? { entry?.artist }
}

extension AppModel {
    /// 지금 Apple Music 이 소리를 내고 있는가
    var appleMusicIsPlayingNow: Bool { activeEngine == .appleMusic && nowPlaying?.isPlaying == true }
    /// 지금 파일 재생이 소리를 내고 있는가
    var filesArePlayingNow: Bool { activeEngine == .files && fw.state?.isPlaying == true }

    /// 이어서 재생 예정에 더한다. next 면 맨 앞, 아니면 맨 뒤.
    func addPending(_ items: [PendingItem], next: Bool, label: String) {
        guard !items.isEmpty else { return }
        if next { pendingChain.insert(contentsOf: items, at: 0) } else { pendingChain.append(contentsOf: items) }
        syncPendingChain()
        showToast((next ? "다음에 재생: " : "대기열에 추가: ") + label)
        Haptics.success()
    }

    func removePending(at offsets: IndexSet) {
        pendingChain.remove(atOffsets: offsets)
        syncPendingChain()
    }

    /// 예정 곡 하나를 다른 자리로 옮긴다(to 는 옮긴 뒤의 번호).
    func movePending(from index: Int, to target: Int) {
        guard pendingChain.indices.contains(index) else { return }
        let to = min(max(target, 0), pendingChain.count - 1)
        guard to != index else { return }
        Haptics.selection()
        pendingChain.insert(pendingChain.remove(at: index), at: to)
        syncPendingChain()
    }

    func clearPending() {
        pendingChain.removeAll()
        syncPendingChain()
    }

    /// 예정 목록을 아이패드에 그대로 알린다(목록 전체를 바꿔 넣는 방식 — 비어 있으면 예약 취소).
    func syncPendingChain() {
        let files = pendingChain.compactMap(\.file)
        if fw.isConnected { fw.chainAfterAppleMusic(files) }
        let entries = pendingChain.compactMap(\.entry)
        if multipeer.isConnected {
            let req = entries.isEmpty ? nil : PlayLibraryRequest(category: .songLibrary, queue: entries)
            multipeer.send(Packet(command: CommandMessage(command: .chainAfterFiles, play: req)))
        }
    }

    /// 재생 엔진이 바뀌면, 이제 재생 중인 엔진의 곡은 이미 이어서 재생이 시작된 것이므로 예정에서 뺀다.
    func activeEngineChangedForChain() {
        guard !pendingChain.isEmpty else { return }
        let before = pendingChain.count
        switch activeEngine {
        case .files: pendingChain.removeAll { $0.file != nil }
        case .appleMusic: pendingChain.removeAll { $0.entry != nil }
        }
        if pendingChain.count != before { syncPendingChain() }
    }
}

/// 대기열 화면 맨 끝: '이어서 재생 예정' 구역 — 지우기만 하면 된다.
struct PendingChainSection: View {
    @ObservedObject var app: AppModel

    var body: some View {
        if !app.pendingChain.isEmpty {
            Section {
                ForEach(Array(app.pendingChain.enumerated()), id: \.element.id) { index, item in
                    HStack(spacing: 0) {
                        LibraryRow(title: item.title, subtitle: item.subtitle, leading: .icon("music.note"))
                            .opacity(0.85)
                        Menu {
                            Button { app.movePending(from: index, to: 0) } label: {
                                Label("맨 위로", systemImage: "arrow.up.to.line")
                            }
                            .disabled(index == 0)
                            Button { app.movePending(from: index, to: index - 1) } label: {
                                Label("위로 이동", systemImage: "arrow.up")
                            }
                            .disabled(index == 0)
                            Button { app.movePending(from: index, to: index + 1) } label: {
                                Label("아래로 이동", systemImage: "arrow.down")
                            }
                            .disabled(index >= app.pendingChain.count - 1)
                            Button { app.movePending(from: index, to: app.pendingChain.count - 1) } label: {
                                Label("맨 아래로", systemImage: "arrow.down.to.line")
                            }
                            .disabled(index >= app.pendingChain.count - 1)
                            Divider()
                            Button(role: .destructive) { app.removePending(at: IndexSet(integer: index)) } label: {
                                Label("지우기", systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.body)
                                .foregroundStyle(.secondary)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                                .accessibilityLabel("\(item.title) 메뉴")
                        }
                        .buttonStyle(.plain)
                    }
                }
                .onDelete { app.removePending(at: $0) }
            } header: {
                HStack {
                    Text("이어서 재생 예정 (\(app.pendingChain.count)곡)")
                    Spacer()
                    Button("모두 지우기", role: .destructive) { app.clearPending() }
                        .font(.caption)
                }
            } footer: {
                Text("지금 대기열이 끝나면 이어서 재생됩니다. ⋯ 메뉴로 순서를 바꾸고, 왼쪽으로 밀어 지울 수 있습니다.")
            }
        }
    }
}
