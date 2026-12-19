// What the web analytics counter is told about a page: the route, never the
// values in the address. Access tokens (?t=, ?access=), emails (?email=),
// sign-in callbacks in the fragment and record ids stay out of every hit.
(function (root) {
  // Path segments that are always followed by an identifier.
  var ID_AFTER = {
    post: 1, u: 1, p: 1, s: 1, chat: 1, model: 1, media: 1, photos: 1,
    admin_selection_project: 1
  };
  // UUIDs, numbers and long strings with digits are identifiers wherever they
  // are. Route names are long too, but never contain a digit.
  var LOOKS_LIKE_ID =
    /^(?:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}|\d+|(?=.*\d)[A-Za-z0-9_.~%-]{16,})$/i;

  function pkAnalyticsPath(pathname) {
    var parts = String(pathname || '/').split('/');
    for (var i = 1; i < parts.length; i++) {
      var part = parts[i];
      if (!part) continue;
      if (part.charAt(0) === '@') {
        parts[i] = '@:tag';
      } else if (ID_AFTER[parts[i - 1]] === 1 || LOOKS_LIKE_ID.test(part)) {
        parts[i] = ':id';
      }
    }
    return parts.join('/') || '/';
  }

  // Origin and masked path. The query string and the fragment are dropped
  // whole: nothing in them is needed to count a page view.
  function pkAnalyticsUrl(href, base) {
    try {
      var url = base ? new URL(String(href), base) : new URL(String(href));
      return url.origin + pkAnalyticsPath(url.pathname);
    } catch (e) {
      return '';
    }
  }

  // Goal parameters: plain values only, and no identifiers.
  function pkAnalyticsParams(params) {
    var out = {};
    if (!params || typeof params !== 'object') return out;
    Object.keys(params).forEach(function (key) {
      var value = params[key];
      var plain = typeof value === 'string' || typeof value === 'number' ||
        typeof value === 'boolean';
      if (!plain || /(^|_)id$/i.test(key)) return;
      if (typeof value === 'string' && LOOKS_LIKE_ID.test(value)) return;
      out[key] = value;
    });
    return out;
  }

  root.pkAnalyticsUrl = pkAnalyticsUrl;
  root.pkAnalyticsParams = pkAnalyticsParams;
  if (typeof module !== 'undefined' && module.exports) {
    module.exports = {
      pkAnalyticsUrl: pkAnalyticsUrl,
      pkAnalyticsPath: pkAnalyticsPath,
      pkAnalyticsParams: pkAnalyticsParams
    };
  }
})(typeof self !== 'undefined' ? self : this);
