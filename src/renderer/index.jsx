import { createRoot } from 'react-dom/client';
import FromScratch from './components/FromScratch';
import 'codemirror/lib/codemirror.css';
import 'codemirror/addon/scroll/simplescrollbars.css';
import 'codemirror/addon/fold/foldgutter.css';
import 'codemirror/addon/dialog/dialog.css';
import './styles/app.scss';

window.fromscratch.init().then(initialState => {
  document.body.dataset.platform = initialState.platform;
  createRoot(document.getElementById('root')).render(<FromScratch initialState={initialState} />);
});
