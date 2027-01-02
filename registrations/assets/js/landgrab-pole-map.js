// A map of the pole's location on the authoring form, on the same CARTO
// Positron tiles as the app. It shows the location the form will send and
// how far off it might be; it doesn't move the pole. This is its own
// bundle, loaded only by the form, like the barcode scanner.
import { Circle, LeafletMap, Marker, TileLayer } from 'leaflet';

(function () {
  const container = document.querySelector('[data-pole-map]');
  if (!container) return;
  const block = container.closest('[data-pole-location]');
  const field = (name) => block.querySelector(`[data-location-field="${name}"]`);

  let map, marker, accuracy;

  function show() {
    const lat = parseFloat(field('latitude').value);
    const lng = parseFloat(field('longitude').value);
    if (!Number.isFinite(lat) || !Number.isFinite(lng)) return;
    const radius = parseFloat(field('accuracy').value) || 0;
    const position = [lat, lng];

    // Leaflet measures the container when it starts, so show it first.
    container.hidden = false;

    if (!map) {
      map = new LeafletMap(container, {
        // One finger scrolls the page, as everywhere else on the form; pinch
        // or the buttons zoom the map.
        dragging: false,
        scrollWheelZoom: false,
      });
      new TileLayer(container.dataset.tileUrl, {
        subdomains: 'abcd',
        maxZoom: 20,
        attribution:
          '© <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors, © <a href="https://carto.com/attribution/">CARTO</a>',
      }).addTo(map);
      accuracy = new Circle(position, { radius, interactive: false }).addTo(map);
      marker = new Marker(position, { interactive: false, keyboard: false }).addTo(map);
    } else {
      accuracy.setLatLng(position).setRadius(radius);
      marker.setLatLng(position);
    }

    // Show the whole accuracy circle, but no closer than street level.
    if (radius > 0) {
      map.fitBounds(accuracy.getBounds(), { maxZoom: 18, padding: [16, 16] });
    } else {
      map.setView(position, 18);
    }
  }

  block.addEventListener('pole:location', show);
  // An edit, or a failed submit, already has a location.
  show();
})();
