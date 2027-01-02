// Camera barcode scanning for the pole authoring form. This is its own
// bundle, loaded only by the form, because quagga2 is too heavy to send to
// every Landgrab page. Pole barcodes are 1D: the tags seen so far are
// Code 128, and Code 39 is the other usual symbology on utility pole tags.
// Interleaved 2 of 5 is left out: its reader turned blurred Code 128 and UPC
// frames into random digits in testing.
import Quagga from '@ericblade/quagga2';

(function () {
  const block = document.querySelector('[data-barcode-scanner]');
  if (!block) return;
  // Camera access needs a secure context; without it, typing is the only way.
  if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) return;

  const input = document.querySelector(`#${block.dataset.barcodeInput}`);
  const button = block.querySelector('[data-scan-button]');
  const viewfinder = block.querySelector('[data-scan-viewfinder]');
  const cancel = block.querySelector('[data-scan-cancel]');
  const status = block.querySelector('[data-scan-status]');

  // A misread rarely repeats, so only take a code read twice in a row.
  const readsNeeded = 2;
  let state = 'idle'; // idle, starting, scanning
  let lastCode = null;
  let repeats = 0;

  block.hidden = false;

  function setStatus(text, isError) {
    status.textContent = text;
    status.classList.toggle('is-error', Boolean(isError));
  }

  function show(scanning) {
    viewfinder.hidden = !scanning;
    cancel.hidden = !scanning;
    button.hidden = scanning;
  }

  function stop() {
    if (state === 'idle') return;
    state = 'idle';
    show(false);
    Quagga.stop();
  }

  const failureMessages = {
    NotAllowedError:
      'Camera access is blocked. Allow it for this site in your browser settings, or type the code.',
    NotFoundError: 'This phone has no camera this page can use. Type the code instead.',
    OverconstrainedError: 'This phone has no camera this page can use. Type the code instead.',
    NotReadableError: 'Another app is using the camera. Close it and try again, or type the code.',
  };

  Quagga.onDetected((result) => {
    if (state !== 'scanning') return;
    const code = result && result.codeResult && result.codeResult.code;
    if (!code) return;

    repeats = code === lastCode ? repeats + 1 : 1;
    lastCode = code;
    if (repeats < readsNeeded) return;

    stop();
    input.value = code;
    input.dispatchEvent(new Event('input', { bubbles: true }));
    setStatus(`Scanned ${code}. Check it matches the code on the pole.`);
    button.textContent = button.dataset.labelAgain;
    button.focus();
  });

  button.addEventListener('click', () => {
    if (state !== 'idle') return;
    state = 'starting';
    lastCode = null;
    repeats = 0;
    show(true);
    setStatus('Starting the camera…');
    cancel.focus();

    Quagga.init(
      {
        inputStream: {
          type: 'LiveStream',
          target: viewfinder,
          constraints: { facingMode: 'environment' },
        },
        decoder: { readers: ['code_128_reader', 'code_39_reader'] },
        // Read across the middle of the frame, under the aiming line, instead
        // of searching for the barcode: quagga2's locator missed Code 128
        // tags at some sizes in testing, and reading the middle didn't.
        locate: false,
      },
      (error) => {
        if (state !== 'starting') {
          // Cancelled while the camera was starting.
          if (!error) Quagga.stop();
          return;
        }
        if (error) {
          state = 'idle';
          show(false);
          setStatus(
            failureMessages[error.name] || 'The camera didn’t start. Try again, or type the code.',
            true,
          );
          button.focus();
          return;
        }
        state = 'scanning';
        Quagga.start();
        setStatus('Point the camera at the barcode and hold it steady.');
      },
    );
  });

  cancel.addEventListener('click', () => {
    release();
    button.focus();
  });

  // Release the camera when the author submits or leaves the page.
  function release() {
    if (state === 'idle') return;
    stop();
    setStatus('');
  }
  input.form.addEventListener('submit', release);
  window.addEventListener('pagehide', release);
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) release();
  });
})();
