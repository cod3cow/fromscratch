import { memo } from 'react';

function Shortcuts({ platform, visible, toggleShortcutsVisible }) {
  const CmdOrCtrl = platform === 'darwin' ? 'Cmd' : 'Ctrl';
  const classNames = `shortcuts ${visible ? 'visible' : ''}`;

  return (
    <div className={classNames}>
      <h3>Shortcuts</h3>

      <button type="button" title="Close shortcuts" onClick={toggleShortcutsVisible}>
        <span>×</span>
      </button>

      <ul>
        <li>
          <span>
            <kbd>{CmdOrCtrl}+up</kbd>
          </span>
          <span>move current line up</span>
        </li>
        <li>
          <span>
            <kbd>{CmdOrCtrl}+down</kbd>
          </span>
          <span>move current line down</span>
        </li>
        <li>
          <span>
            <kbd>{CmdOrCtrl}+d</kbd>
          </span>
          <span>delete current line</span>
        </li>
        <li>
          <span>
            <kbd>{CmdOrCtrl}+w/q</kbd>
          </span>
          <span>close application</span>
        </li>
        <li>
          <span>
            <kbd>{CmdOrCtrl} +/=</kbd>
          </span>
          <span>zoom text in</span>
        </li>
        <li>
          <span>
            <kbd>{CmdOrCtrl} -</kbd>
          </span>
          <span>zoom text out</span>
        </li>
        <li>
          <span>
            <kbd>{CmdOrCtrl}+0</kbd>
          </span>
          <span>reset text size</span>
        </li>
        <li>
          <span>
            <kbd>{CmdOrCtrl}+]/[/k</kbd>
          </span>
          <span>fold note collapsing</span>
        </li>
        <li>
          <span>
            <kbd>{CmdOrCtrl}+f</kbd>
          </span>
          <span>search (you can also use regular expressions, by starting and ending with a /)</span>
        </li>
        <li>
          <span>
            <kbd>shift+{CmdOrCtrl}+f</kbd>
          </span>
          <span>replace</span>
        </li>
        <li>
          <span>
            <kbd>shift+{CmdOrCtrl}+r</kbd>
          </span>
          <span>replace all</span>
        </li>
        <li>
          <span>
            <kbd>{CmdOrCtrl}+g</kbd>
          </span>
          <span>
            jump to line (you can also use &lt;line&gt;:&lt;character&gt; notation, or go relative lines with
            +&lt;line&gt; and -&lt;line&gt;)
          </span>
        </li>
        <li>
          <span>
            <kbd>{CmdOrCtrl}+/</kbd> or <kbd>{CmdOrCtrl}+l</kbd>
          </span>
          <span>Add or toggle a checkbox</span>
        </li>
        <li>
          <span>
            <kbd>f11</kbd>
          </span>
          <span>Toggle fullscreen</span>
        </li>
        <li>
          <span>
            <kbd>{CmdOrCtrl}+i</kbd>
          </span>
          <span>Toggle light/dark (toggling back follows the system again)</span>
        </li>
        {platform !== 'darwin' && (
          <li>
            <span>
              <kbd>alt</kbd>
            </span>
            <span>show or hide menu</span>
          </li>
        )}
        <li>
          <span>
            <kbd>{CmdOrCtrl}+s</kbd>
          </span>
          <span>...this does nothing.</span>
        </li>
      </ul>
    </div>
  );
}

export default memo(Shortcuts);
