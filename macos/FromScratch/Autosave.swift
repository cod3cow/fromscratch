import Foundation

// The editor and scheduling state stay on the main thread. Each write takes an immutable snapshot.
final class Autosave {
  private let store: NoteStore
  private let readNote: () -> String
  private let readFolds: () -> [FoldPosition]
  private let showError: (Error?) -> Void
  private let writer = DispatchQueue(label: "eco.schmidt.FromScratch.save")
  private var timer: Timer?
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

  var hasUnsavedChanges: Bool { dirty || foldsDirty || writing }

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
    if writing {
      flushRequested = true
      return
    }
    guard dirty || foldsDirty else {
      finish(success: true)
      return
    }

    let snapshot = dirty ? readNote() : nil
    let positions = foldsDirty ? readFolds() : nil
    dirty = false
    foldsDirty = false
    writing = true
    writer.async { [self] in
      let result = Result {
        if let snapshot { try store.save(snapshot) }
        if let positions { try store.saveFolds(positions) }
      }
      DispatchQueue.main.async {
        self.didWrite(result, wroteNote: snapshot != nil, wroteFolds: positions != nil)
      }
    }
  }

  private func didWrite(_ result: Result<Void, Error>, wroteNote: Bool, wroteFolds: Bool) {
    writing = false
    var success = true
    switch result {
    case .success:
      showError(nil)
    case .failure(let error):
      dirty = dirty || wroteNote
      foldsDirty = foldsDirty || wroteFolds
      success = false
      showError(error)
    }

    if flushRequested || (success && completion != nil && (dirty || foldsDirty)) {
      flushRequested = false
      flush()
    } else {
      finish(success: success)
    }
  }

  private func finish(success: Bool) {
    let callback = completion
    completion = nil
    callback?(success)
  }
}
