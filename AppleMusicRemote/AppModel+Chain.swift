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

    /// 이어서 재생 예정에 더한다. 맨 뒤(대기열에 추가)면 예정 목록 끝에 붙인다.
    /// next(다음에 재생)면 지금 곡 바로 다음에 끼워 넣어야 하므로, 지금 엔진 대기열에 남은 곡들을 예정 목록으로 옮겨
    /// 새 곡들 뒤에 잇는다 — 지금 곡이 끝나면 새 곡이 먼저 재생되고 그다음에 원래 남은 곡들이 이어진다.
    func addPending(_ items: [PendingItem], next: Bool, label: String) {
        guard !items.isEmpty else { return }
        if next {
            let remainder = takeRemainderOfPlayingQueue()
            pendingChain.insert(contentsOf: items + remainder, at: 0)
        } else {
            pendingChain.append(contentsOf: items)
        }
        syncPendingChain()
        showToast((next ? "다음에 재생: " : "대기열에 추가: ") + label)
        Haptics.success()
    }

    /// 지금 재생 중인 엔진의 대기열에서 지금 곡 뒤에 남은 곡들을 떼어 낸다(엔진 대기열은 지금 곡까지만 남는다).
    private func takeRemainderOfPlayingQueue() -> [PendingItem] {
        switch activeEngine {
        case .files:
            let queue = fw.state?.queue ?? []
            guard let cur = fw.state?.currentIndex, queue.indices.contains(cur) else { return [] }
            var indices: [Int] = []
            var items: [PendingItem] = []
            for i in (cur + 1)..<queue.count {
                guard let t = FWMapping.queueTrack(from: queue[i]) else { continue }
                indices.append(i)
                items.append(PendingItem(file: t))
            }
            if !indices.isEmpty { fw.removeFromQueue(at: indices) }
            return items
        case .appleMusic:
            let upcoming = QueueLogic.upcoming(appQueue, cur: queueCurrent)
            guard upcoming.count > 1 else { return [] }
            editQueue([upcoming[0].id])   // 지금 곡만 남긴다(곡이 넘어가는 순간 적용)
            return upcoming.dropFirst().map { PendingItem(entry: $0) }
        }
    }

    /// 지금 재생 중인 엔진의 "지금 곡 + 남은 곡"을 예정 목록 맨 앞으로 옮긴다('지금 재생' 이 다른 엔진 곡일 때).
    /// 새 곡이 끝나면 듣던 곡부터 원래 순서대로 이어 재생된다 — 대기열이 지워지지 않는다(듣던 곡은 처음부터 다시 재생).
    /// 옮길 곡이 없으면 false.
    @discardableResult
    func stashPlayingQueueForPlayNow() -> Bool {
        var stash: [PendingItem] = []
        switch activeEngine {
        case .files:
            let queue = fw.state?.queue ?? []
            guard let cur = fw.state?.currentIndex, queue.indices.contains(cur),
                  let first = FWMapping.queueTrack(from: queue[cur]) else { return false }
            stash = [PendingItem(file: first)] + takeRemainderOfPlayingQueue()
        case .appleMusic:
            guard hasCurrentTrack,
                  let first = QueueLogic.upcoming(appQueue, cur: queueCurrent).first else { return false }
            stash = [PendingItem(entry: first)] + takeRemainderOfPlayingQueue()
        }
        pendingChain.insert(contentsOf: stash, at: 0)
        syncPendingChain()
        return true
    }

    /// 예정 곡을 탭/메뉴로 바로 재생한다. fromHere 면 이 곡부터(앞쪽 곡은 건너뜀), 아니면 이 곡 하나만 재생하고
    /// 나머지 예정은 그대로 둔다. 같은 엔진 곡이 이어지는 구간은 함께 재생하고, 그 뒤 구간부터 다시 예정으로 남는다.
    func playPending(at index: Int, fromHere: Bool) {
        guard pendingChain.indices.contains(index) else { return }
        let item = pendingChain[index]
        if !fromHere {
            pendingChain.remove(at: index)
            syncPendingChain()
            playPendingRun([item])
            return
        }
        // 이 곡부터, 같은 엔진 곡이 이어지는 만큼을 한 구간으로 재생
        var run: [PendingItem] = []
        var i = index
        while i < pendingChain.count, (pendingChain[i].file != nil) == (item.file != nil) {
            run.append(pendingChain[i]); i += 1
        }
        pendingChain = Array(pendingChain[i...])
        syncPendingChain()
        playPendingRun(run)
    }

    private func playPendingRun(_ run: [PendingItem]) {
        let files = run.compactMap(\.file)
        if !files.isEmpty {
            playFiles(files, startAt: 0)
        } else {
            playEntries(run.compactMap(\.entry))
        }
    }

    /// 선택 삭제용: 이 id 의 예정 곡들을 지운다.
    func removePending(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        pendingChain.removeAll { ids.contains($0.id) }
        syncPendingChain()
    }

    /// 선택 화면용 '이어서 재생 예정' 구역(없으면 nil)
    var pendingSelectSection: QueueSelectSection? {
        guard !pendingChain.isEmpty else { return nil }
        return QueueSelectSection(id: "pending", title: "이어서 재생 예정 (\(pendingChain.count)곡)",
                                  items: pendingChain.map { QueueSelectItem(id: "p-\($0.id.uuidString)", title: $0.title, subtitle: $0.subtitle) })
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
    /// 같은 엔진 곡이 이어지는 것끼리 구간(run)으로 묶어 보낸다.
    func syncPendingChain() {
        var runs: [FWRemoteChainRun] = []
        for item in pendingChain {
            if let f = item.file {
                if let last = runs.last, last.files != nil {
                    runs[runs.count - 1].files?.append(f)
                } else {
                    runs.append(FWRemoteChainRun(files: [f]))
                }
            } else if let e = item.entry {
                let m = FWRemoteChainMusic(id: e.id, title: e.title, artist: e.artist, storeID: e.storeID)
                if let last = runs.last, last.music != nil {
                    runs[runs.count - 1].music?.append(m)
                } else {
                    runs.append(FWRemoteChainRun(music: [m]))
                }
            }
        }
        if fw.isConnected { fw.setChain(runs) }
    }

    /// 재생 엔진이 바뀌면, 이제 재생 중인 엔진의 앞쪽 구간은 이미 이어서 재생이 시작된 것이므로 예정에서 뺀다.
    func activeEngineChangedForChain() {
        guard !pendingChain.isEmpty else { return }
        let before = pendingChain.count
        switch activeEngine {
        case .files:
            while let first = pendingChain.first, first.file != nil { pendingChain.removeFirst() }
        case .appleMusic:
            while let first = pendingChain.first, first.entry != nil { pendingChain.removeFirst() }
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
