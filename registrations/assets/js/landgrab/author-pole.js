// Pole authoring form (/author/poles/new and /edit). Reads the phone's
// location with the Geolocation API into the form's hidden latitude,
// longitude and accuracy fields, and guards the submit: a pole needs a
// location, and a slow photo upload shouldn't be sent twice.
(function () {
  const form = document.querySelector('[data-author-pole-form]');
  if (!form) return;
  const block = form.querySelector('[data-pole-location]');
  const button = block.querySelector('[data-location-button]');
  const status = block.querySelector('[data-location-status]');
  const field = (name) => block.querySelector(`[data-location-field="${name}"]`);
  const latitude = field('latitude');
  const longitude = field('longitude');
  const accuracy = field('accuracy');

  // After a failed submit, start the author at the first thing to fix.
  const firstInvalid = form.querySelector('[aria-invalid="true"], [data-location-error]');
  if (firstInvalid) {
    (firstInvalid.matches('[data-location-error]') ? button : firstInvalid).focus();
  }

  function setStatus(text, isError) {
    status.textContent = text;
    status.classList.toggle('is-error', Boolean(isError));
  }

  function clearServerError() {
    const serverError = block.querySelector('[data-location-error]');
    if (serverError) serverError.remove();
    button.removeAttribute('aria-describedby');
  }

  // aria-disabled rather than disabled, so the button keeps keyboard focus
  // while the phone looks for its location.
  function setWaiting(waiting) {
    if (waiting) {
      button.setAttribute('aria-disabled', 'true');
    } else {
      button.removeAttribute('aria-disabled');
    }
  }

  const failureMessages = {
    1: 'Location access is blocked. Allow it for this site in your browser settings, then try again.',
    2: 'Your phone couldn’t find its location. Move somewhere with a clearer view of the sky and try again.',
    3: 'Finding your location took too long. Try again.',
  };

  button.addEventListener('click', () => {
    if (button.getAttribute('aria-disabled') === 'true') return;

    if (!('geolocation' in navigator)) {
      setStatus('This browser can’t share its location. Open this page in Safari or Chrome.', true);
      return;
    }

    setWaiting(true);
    setStatus('Finding your location…');

    navigator.geolocation.getCurrentPosition(
      (position) => {
        const { latitude: lat, longitude: lng, accuracy: acc } = position.coords;
        latitude.value = lat;
        longitude.value = lng;
        accuracy.value = acc;
        clearServerError();
        // The map (landgrab-pole-map.js) reads the new values from the fields.
        block.dispatchEvent(new CustomEvent('pole:location'));
        setStatus(`${lat.toFixed(5)}, ${lng.toFixed(5)} · within ${Math.round(acc)} m`);
        button.textContent = button.dataset.labelSet;
        setWaiting(false);
      },
      (error) => {
        setStatus(failureMessages[error.code] || 'Couldn’t get your location. Try again.', true);
        setWaiting(false);
      },
      { enableHighAccuracy: true, timeout: 30000, maximumAge: 0 },
    );
  });

  // The native "2 files" text is hidden with the input, so say what's chosen.
  const photoInput = form.querySelector('[data-photo-input]');
  const photosChosen = form.querySelector('[data-photos-chosen]');
  photoInput.addEventListener('change', () => {
    const count = photoInput.files.length;
    photosChosen.textContent =
      count === 0 ? '' : `${count} ${count === 1 ? 'photo' : 'photos'} chosen`;
  });

  form.addEventListener('submit', (event) => {
    if (!latitude.value || !longitude.value) {
      event.preventDefault();
      setStatus('Get a location before submitting.', true);
      button.focus();
      return;
    }

    const submit = form.querySelector('[type="submit"]');
    if (submit.disabled) {
      event.preventDefault();
      return;
    }
    // Disable after this event finishes so the browser still submits the form.
    setTimeout(() => {
      submit.disabled = true;
      submit.textContent = submit.dataset.submittingLabel;
    });
  });
})();
