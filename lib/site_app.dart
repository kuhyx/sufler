/// Whether this is the public browser version (scripts/build_site_app.sh): no
/// PC behind it, everything stays in the visitor's browser.
const siteApp = bool.fromEnvironment('SITE_APP');
