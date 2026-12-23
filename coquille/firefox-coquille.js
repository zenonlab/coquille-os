// Firefox starts without sending anything to Mozilla (23/12/2026): with nothing to send, it no longer opens the
// « Privacy notice » tab at the first start. DEFAULTS only (never locked): the user changes them in Firefox's settings.
// Read from Firefox's own folder of vendor defaults, beside the distribution's vendor.js. Route tests/vm/101-navigateur.sh.
// Never the terms of use accepted here in the user's name (SkipTermsOfUse, browser.termsofuse.*).
pref("datareporting.policy.dataSubmissionEnabled", false);
pref("datareporting.healthreport.uploadEnabled", false);
