import { useCallback, useEffect, useRef, useState } from 'react';
import CodeMirror from 'codemirror';
import 'codemirror/addon/scroll/simplescrollbars';
import 'codemirror/addon/selection/active-line';
import 'codemirror/addon/fold/foldcode';
import 'codemirror/addon/fold/indent-fold';
import 'codemirror/addon/fold/foldgutter';
import 'codemirror/addon/dialog/dialog';
import 'codemirror/addon/search/searchcursor';
import 'codemirror/addon/search/search';
import 'codemirror/addon/search/jump-to-line';
import 'codemirror/addon/search/matchesonscrollbar';
import 'codemirror/keymap/sublime';

import Shortcuts from './Shortcuts';

const api = window.fromscratch;

const DEFAULT_CONTENT =
  '|> Welcome to FromScratch.\n\n\n' +
  "This app saves everything you type automatically, there's no need to save manually." +
  '\n\nYou can type neat arrows like these: ' +
  '->, -->, ->> and =>, courtesy of the font "Fira Code".\n\n' +
  '\tFromScratch also does automatic indenting\n' +
  "\tand more. So delete this text & let's go!";

const CHECKBOX = { checked: '[✓] ', unchecked: '[ ] ' };

const toggleCheckboxes = cm => {
  cm.listSelections().forEach(selection => {
    const firstLine = Math.min(selection.anchor.line, selection.head.line);
    const lastLine = Math.max(selection.anchor.line, selection.head.line);

    for (let line = firstLine; line <= lastLine; line += 1) {
      const text = cm.getLine(line);
      const padding = Math.max(text.search(/\S/), 0);
      const trimmed = text.trimStart();
      const from = { line, ch: padding };
      const to = { line, ch: padding + 4 };

      if (trimmed.trim() === '') {
        cm.replaceRange(CHECKBOX.unchecked, { line, ch: text.length });
      } else if (trimmed.startsWith(CHECKBOX.checked)) {
        cm.replaceRange(CHECKBOX.unchecked, from, to);
      } else if (trimmed.startsWith(CHECKBOX.unchecked)) {
        cm.replaceRange(CHECKBOX.checked, from, to);
      } else {
        cm.replaceRange(CHECKBOX.unchecked, from);
      }
    }
  });
};

const buildExtraKeys = platform => {
  const mod = platform === 'darwin' ? 'Cmd-' : 'Ctrl-';
  const fold = cm => cm.foldCode(cm.getCursor());
  return {
    'Shift-Tab': 'indentLess',
    Esc: 'clearSearch',
    'Alt-G': false,
    [`${mod}Up`]: 'swapLineUp',
    [`${mod}Down`]: 'swapLineDown',
    [`${mod}K`]: fold,
    [`${mod}[`]: fold,
    [`${mod}]`]: fold,
    [`${mod}F`]: 'findPersistent',
    [`Shift-${mod}F`]: 'replace',
    [`Shift-${mod}R`]: 'replaceAll',
    [`${mod}G`]: 'jumpToLine',
    [`${mod}L`]: toggleCheckboxes,
    [`${mod}/`]: toggleCheckboxes,
  };
};

const getFolds = cm =>
  cm
    .getAllMarks()
    .filter(mark => mark.collapsed && mark.type === 'range')
    .reverse()
    .map(mark => {
      const { from } = mark.find();
      return [from.line, from.ch];
    });

const clampFontSize = size => Math.round(Math.min(Math.max(size, 0.5), 2.5) * 10) / 10;

export default function FromScratch({ initialState }) {
  const containerRef = useRef(null);
  const cmRef = useRef(null);

  const [fontSize, setFontSize] = useState(initialState.fontSize);
  const [accentColor, setAccentColor] = useState(initialState.accentColor);
  const [saveMessageVisible, setSaveMessageVisible] = useState(false);
  const [latestVersion, setLatestVersion] = useState(null);
  const [shortcutsVisible, setShortcutsVisible] = useState(false);

  // Create the editor once. It is uncontrolled: CodeMirror owns the text, we just persist it.
  useEffect(() => {
    const cm = CodeMirror(containerRef.current, {
      value: initialState.content ?? DEFAULT_CONTENT,
      styleActiveLine: true,
      lineNumbers: false,
      lineWrapping: true,
      theme: 'fromscratch',
      autofocus: true,
      scrollbarStyle: 'overlay',
      indentUnit: 4,
      tabSize: 4,
      indentWithTabs: true,
      cursorScrollMargin: 40,
      foldOptions: {
        rangeFinder: CodeMirror.fold.indent,
        scanUp: true,
        widget: ' … ',
      },
      foldGutter: true,
      gutters: ['CodeMirror-foldgutter'],
      extraKeys: buildExtraKeys(initialState.platform),
    });
    cmRef.current = cm;

    initialState.folds.forEach(([line, ch]) => cm.foldCode(CodeMirror.Pos(line, ch)));

    let foldTimer;
    const saveFolds = () => {
      clearTimeout(foldTimer);
      foldTimer = setTimeout(() => api.setItem('folds', { folds: getFolds(cm) }), 300);
    };

    cm.on('changes', () => {
      api.writeContent(cm.getValue());
      saveFolds();
    });
    cm.on('fold', saveFolds);
    cm.on('unfold', saveFolds);

    api.ready();

    return () => {
      clearTimeout(foldTimer);
      cm.getWrapperElement().remove();
      cmRef.current = null;
    };
  }, [initialState]);

  // CodeMirror measures its text, so it needs a refresh after the font size changes.
  useEffect(() => {
    api.setItem('fontSize', fontSize);
    if (cmRef.current) cmRef.current.refresh();
  }, [fontSize]);

  // The system accent colour (null = use the CSS fallback). Set on the root so dialogs and the
  // shortcuts overlay pick it up too. Light/dark itself is pure CSS via prefers-color-scheme.
  useEffect(() => {
    const root = document.documentElement.style;
    if (accentColor) root.setProperty('--accent', accentColor);
    else root.removeProperty('--accent');
  }, [accentColor]);

  const updateFont = useCallback((diff, reset) => {
    setFontSize(current => (reset ? 1 : clampFontSize(current + diff)));
  }, []);

  const toggleShortcuts = useCallback(() => setShortcutsVisible(visible => !visible), []);

  useEffect(() => {
    let saveTimer;
    const unsubscribe = api.onAction((action, payload) => {
      switch (action) {
        case 'save':
          clearTimeout(saveTimer);
          setSaveMessageVisible(true);
          saveTimer = setTimeout(() => setSaveMessageVisible(false), 1000);
          break;
        case 'reset-font':
          updateFont(0, true);
          break;
        case 'increase-font':
          updateFont(0.1);
          break;
        case 'decrease-font':
          updateFont(-0.1);
          break;
        case 'accent-color':
          setAccentColor(payload);
          break;
        case 'toggle-shortcuts':
          toggleShortcuts();
          break;
        case 'show-update-msg':
          if (payload !== initialState.hideUpdateMessageFor) setLatestVersion(payload);
          break;
        default:
          break;
      }
    });
    return () => {
      clearTimeout(saveTimer);
      unsubscribe();
    };
  }, [initialState, updateFont, toggleShortcuts]);

  useEffect(() => {
    const prevent = event => event.preventDefault();
    document.addEventListener('dragover', prevent);
    document.addEventListener('drop', prevent);
    return () => {
      document.removeEventListener('dragover', prevent);
      document.removeEventListener('drop', prevent);
    };
  }, []);

  const openDownloadPage = () => {
    api.openReleases();
    setLatestVersion(null);
  };

  const hideUpdateMessage = event => {
    event.stopPropagation();
    api.setItem('hideUpdateMessage', { version: latestVersion });
    setLatestVersion(null);
  };

  const style = { fontSize: `${fontSize}rem` };

  return (
    <div style={style} data-platform={initialState.platform}>
      <div className="editor" ref={containerRef} />

      <div className={saveMessageVisible ? 'nosave active' : 'nosave'}>Already saved! ;)</div>

      <div onClick={openDownloadPage} className={latestVersion ? 'updater active' : 'updater'}>
        There&apos;s an update available! Get version {latestVersion}
        <span title="Don't show this again until next available update" onClick={hideUpdateMessage}>
          ×
        </span>
      </div>

      <div className="titlebar" />

      <Shortcuts platform={initialState.platform} visible={shortcutsVisible} toggleShortcutsVisible={toggleShortcuts} />
    </div>
  );
}
