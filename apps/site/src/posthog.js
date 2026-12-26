// The parts of PostHog the page uses, loaded lazily by analytics.js. Named imports, so the
// rest of the extensions bundle is dropped. The last two register themselves, which saves
// PostHog fetching them from its servers at runtime.
import posthog from 'posthog-js/dist/module.slim.no-external'
import { AnalyticsExtensions, ErrorTrackingExtensions } from 'posthog-js/dist/extension-bundles'
import 'posthog-js/dist/web-vitals'
import 'posthog-js/dist/exception-autocapture'

export const extensionClasses = {
  webVitalsAutocapture: AnalyticsExtensions.webVitalsAutocapture,
  ...ErrorTrackingExtensions,
}
export default posthog
