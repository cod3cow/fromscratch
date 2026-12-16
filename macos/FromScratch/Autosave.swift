import Foundation

// The editor and scheduling state stay on the main thread. Each write takes an immutable snapshot.
final class Autosave {
  private struct Settings {
    var fontScale: Double?
    var appearance: (Theme, Bool)?
    var windowState: WindowState?
    var hiddenUpdateVersion: String?

    var isEmpty: Bool { fontScale == nil && appearance == nil && windowState == nil && hiddenUpdateVersion == nil }

    func save(to store: NoteStore) -> (failed: Settings, error: Error?) {
      var failed = Settings()
      var problem: Error?
      if let fontScale {
        do { try store.saveFontScale(fontScale) }
        catch { failed.fontScale = fontScale; problem = error }
      }
      if let (theme, light) = appearance {
        do { try store.saveAppearance(theme, light: light) }
        catch { failed.appearance = appearance; problem = problem ?? error }
      }
      if let windowState {
        do { try store.saveWindowState(windowState) }
        catch { failed.windowState = windowState; problem = problem ?? error }
      }
      if let hiddenUpdateVersion {
        do { try store.saveHiddenUpdateVersion(hiddenUpdateVersion) }
        catch { failed.hiddenUpdateVersion = hiddenUpdateVersion; problem = problem ?? error }
      }
      return (failed, problem)
    }

    mutating func retry(_ failed: Settings) {
      fontScale = fontScale ?? failed.fontScale
      appearance = appearance ?? failed.appearance
      windowState = windowState ?? failed.windowState
      hiddenUpdateVersion = hiddenUpdateVersion ?? failed.hiddenUpdateVersion
    }
  }

  private let store: NoteStore
  private let readNote: () -> String
  private let readFolds: () -> [FoldPosition]
  private let showError: (Error?) -> Void
  private let writer = DispatchQueue(label: "eco.schmidt.FromScratch.save")
  private var timer: Timer?
  private var windowTimer: Timer?
  private var settings = Settings()
  private var dirty = false
  private var foldsDirty = false
  private var writing = false
  private var flushRequested = false
  private var completion: ((Bool) -> Void)?

  init(store: NoteStore, readNote: @escaping () -> String,
    readFolds: @escaping () -> [FoldPosition], showError: @escaping (Error?) -> Void
  ) {
    self.store = store
    self.readNote = readNote
    self.readFolds = readFolds
    self.showError = showError
  }

  var hasUnsavedChanges: Bool { dirty || foldsDirty || !settings.isEmpty || writing }

  func fontChanged(_ scale: Double) {
    settings.fontScale = scale
    flush()
  }

  func appearanceChanged(_ theme: Theme, light: Bool) {
    settings.appearance = (theme, light)
    flush()
  }

  func hideUpdate(_ version: String) {
    settings.hiddenUpdateVersion = version
    flush()
  }

  func windowChanged(_ state: WindowState) {
    settings.windowState = state
    windowTimer?.invalidate()
    let timer = Timer(timeInterval: 0.25, repeats: false) { [weak self] _ in self?.flush() }
    windowTimer = timer
    RunLoop.main.add(timer, forMode: .common)
  }

  func noteChanged() {
    dirty = true
    foldsChanged()
  }

  func foldsChanged() {
    foldsDirty = true
    timer?.invalidate()
    let timer = Timer(timeInterval: 0.3, repeats: false) { [weak self] _ in self?.flush() }
    self.timer = timer
    RunLoop.main.add(timer, forMode: .common)
  }

  func flush(onCompletion: ((Bool) -> Void)? = nil) {
    if let onCompletion { completion = onCompletion }
    timer?.invalidate()
    timer = nil
    windowTimer?.invalidate()
    windowTimer = nil
    if writing {
      flushRequested = true
      return
    }
    guard dirty || foldsDirty || !settings.isEmpty else {
      finish(success: true)
      return
    }

    let snapshot = dirty ? readNote() : nil
    let positions = foldsDirty ? readFolds() : nil
    let settingSnapshot = settings
    settings = Settings()
    dirty = false
    foldsDirty = false
    writing = true
    writer.async { [self] in
      let result = Result {
        if let snapshot { try store.save(snapshot) }
        if let positions { try store.saveFolds(positions) }
      }
      let settingResult = settingSnapshot.save(to: store)
      DispatchQueue.main.async {
        self.didWrite(result, wroteNote: snapshot != nil, wroteFolds: positions != nil,
          failedSettings: settingResult.failed, settingsError: settingResult.error)
      }
    }
  }

  private func didWrite(_ result: Result<Void, Error>, wroteNote: Bool, wroteFolds: Bool,
    failedSettings: Settings, settingsError: Error?
  ) {
    writing = false
    let newerChanges = hasUnsavedChanges
    var noteError: Error?
    if case .failure(let error) = result {
      dirty = dirty || wroteNote
      foldsDirty = foldsDirty || wroteFolds
      noteError = error
    }
    settings.retry(failedSettings)
    showError(noteError ?? settingsError)

    if flushRequested || (noteError == nil && completion != nil && newerChanges) {
      flushRequested = false
      flush()
    } else {
      finish(success: noteError == nil)
    }
  }

  private func finish(success: Bool) {
    let callback = completion
    completion = nil
    callback?(success)
  }
}
