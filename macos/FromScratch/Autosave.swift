import Foundation

// The editor and scheduling state stay on the main thread. Each write takes an immutable snapshot.
final class Autosave {
  private let store: NoteStore
  private let readNote: () -> String
  private let showError: (Error?) -> Void
  private let writer = DispatchQueue(label: "eco.schmidt.FromScratch.save")
  private var timer: Timer?
  private var dirty = false
  private var writing = false
  private var flushRequested = false
  private var completion: ((Bool) -> Void)?

  init(store: NoteStore, readNote: @escaping () -> String, showError: @escaping (Error?) -> Void) {
    self.store = store
    self.readNote = readNote
    self.showError = showError
  }

  var hasUnsavedChanges: Bool { dirty || writing }

  func noteChanged() {
    dirty = true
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
    guard dirty else {
      finish(success: true)
      return
    }

    dirty = false
    writing = true
    let snapshot = readNote()
    writer.async { [self] in
      let result = Result { try store.save(snapshot) }
      DispatchQueue.main.async { self.didWrite(result) }
    }
  }

  private func didWrite(_ result: Result<Void, Error>) {
    writing = false
    var success = true
    switch result {
    case .success:
      showError(nil)
    case .failure(let error):
      dirty = true
      success = false
      showError(error)
    }

    if flushRequested {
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
