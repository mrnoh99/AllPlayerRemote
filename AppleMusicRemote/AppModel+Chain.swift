import SwiftUI

/// '이어서 재생 예정' 항목: 지금 재생 중인 엔진과 다른 엔진의 곡. 사용자는 곡이 어디서 오는지 구분하지 않고
/// 그냥 대기열에 더하고 뺀다. 이 목록은 아이패드가 소유한다 — 현재 대기열이 끝나면 아이패드가 알아서 다른 엔진으로
/// 이어 재생한다(곡 사이는 끊긴다). 리모컨은 아이패드가 보내는 목록을 보여 주고 편집 명령만 보낸다.
struct PendingItem: Identifiable {
    var id: String = UUID().uuidString   // 아이패드가 정한 항목 id(보내기 전에는 임시 값)
    var file: FWRemoteQueueTrack?   // 외장하드 파일 곡
    var entry: QueueEntry?          // Apple Music 곡

    init(file: FWRemoteQueueTrack) { self.file = file }
    init(entry: QueueEntry) { self.entry = entry }
    init(item: FWRemoteChainItem) {
        id = item.id
        file = item.file
        entry = item.music.map { QueueEntry(id: $0.id, title: $0.title, artist: $0.artist, storeID: $0.storeID) }
    }

    var title: String { file?.title ?? entry?.title ?? "" }
    var subtitle: String? { entry?.artist }

    /// 아이패드로 보내는 모양(id 는 아이패드가 새로 정한다)
    var wire: FWRemoteChainItem {
        if let f = file { return FWRemoteChainItem(file: f) }
        let e = entry ?? QueueEntry(id: "", title: "")
        return FWRemoteChainItem(music: FWRemoteChainMusic(id: e.id, title: e.title, artist: e.artist, storeID: e.storeID))
    }
}

extension AppModel {
    /// 지금 Apple Music 이 소리를 내고 있는가
    var appleMusicIsPlayingNow: Bool { activeEngine == .appleMusic && nowPlaying?.isPlaying == true }
    /// 지금 파일 재생이 소리를 내고 있는가
    var filesArePlayingNow: Bool { activeEngine == .files && fw.state?.isPlaying == true }

    /// 이어서 재생 예정에 더한다. next(다음에 재생)면 지금 곡 바로 다음, 아니면 맨 뒤.
    /// 어디에 어떻게 끼워 넣을지(남은 곡을 옮기는 일 포함)는 아이패드가 정한다.
    func addPending(_ items: [PendingItem], next: Bool, label: String) {
        guard !items.isEmpty else { return }
        guard fw.isConnected else {
            showToast("⚠️ 아이패드의 AllPlayer와 연결되어 있지 않습니다")
            return
        }
        fw.chainAdd(items.map(\.wire), placement: next ? "next" : "later")
        showToast((next ? "다음에 재생: " : "대기열에 추가: ") + label)
        Haptics.success()
    }

    /// 예정 곡을 탭/메뉴로 바로 재생한다. fromHere 면 이 곡부터(같은 엔진 곡이 이어지는 구간, 앞쪽은 건너뜀), 아니면 이 곡 하나만.
    func playPending(at index: Int, fromHere: Bool) {
        guard pendingChain.indices.contains(index) else { return }
        fw.chainPlay(id: pendingChain[index].id, fromHere: fromHere)
        withAnimation { showNowPlaying = true }
    }

    func removePending(at offsets: IndexSet) {
        removePending(ids: Set(offsets.compactMap { pendingChain.indices.contains($0) ? pendingChain[$0].id : nil }))
    }

    /// 선택 삭제용: 이 id 의 예정 곡들을 지운다.
    func removePending(ids: Set<String>) {
        guard !ids.isEmpty else { return }
        fw.chainRemove(Array(ids))
    }

    /// 선택 화면용 '이어서 재생 예정' 구역(없으면 nil)
    var pendingSelectSection: QueueSelectSection? {
        guard !pendingChain.isEmpty else { return nil }
        return QueueSelectSection(id: "pending", title: "이어서 재생 예정 (\(pendingChain.count)곡)",
                                  items: pendingChain.map { QueueSelectItem(id: "p-\($0.id)", title: $0.title, subtitle: $0.subtitle) })
    }

    /// 예정 곡 하나를 다른 자리로 옮긴다(to 는 옮긴 뒤의 번호).
    func movePending(from index: Int, to target: Int) {
        guard pendingChain.indices.contains(index) else { return }
        let to = min(max(target, 0), pendingChain.count - 1)
        guard to != index else { return }
        Haptics.selection()
        fw.chainMove(id: pendingChain[index].id, toIndex: to)
    }

    func clearPending() {
        fw.chainClear()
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
                        Button {
                            Haptics.light()
                            app.playPending(at: index, fromHere: true)
                        } label: {
                            LibraryRow(title: item.title, subtitle: item.subtitle, leading: .icon("music.note"))
                        }
                        .buttonStyle(.plain)
                        Menu {
                            Button { app.playPending(at: index, fromHere: false) } label: {
                                Label("지금 재생", systemImage: "play.fill")
                            }
                            Button { app.playPending(at: index, fromHere: true) } label: {
                                Label("여기부터 재생", systemImage: "play.circle")
                            }
                            Divider()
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
            }
        }
    }
}
