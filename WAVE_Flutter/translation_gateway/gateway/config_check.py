"""Secret-safe local configuration preflight for WAVE live group translation."""
from __future__ import annotations

import os

from .provider_factory import configured_provider_mode


def configuration_report() -> dict[str, object]:
    mode = configured_provider_mode()
    required = {
        "SUPABASE_URL": os.getenv("SUPABASE_URL", "").startswith("https://"),
        "SUPABASE_PUBLISHABLE_KEY": bool(
            os.getenv("SUPABASE_PUBLISHABLE_KEY") or os.getenv("SUPABASE_ANON_KEY")),
        "SUPABASE_SERVICE_ROLE_KEY": bool(os.getenv("SUPABASE_SERVICE_ROLE_KEY")),
    }
    required["GEMINI_AUTH"] = bool(os.getenv("GEMINI_API_KEY", "").strip() or
        os.getenv("GOOGLE_CLOUD_PROJECT", "").strip())
    location = os.getenv("GOOGLE_CLOUD_LOCATION", "global").strip()
    valid_location = bool(location) and "/" not in location and "\\" not in location
    return {
        "provider_mode": mode,
        "google_cloud_location_valid": valid_location,
        "checks": required,
        "ready": all(required.values()) and valid_location,
    }


def main() -> int:
    report = configuration_report()
    print(f"WAVE provider mode: {report['provider_mode']}")
    for name, configured in report["checks"].items():
        print(f"{'OK' if configured else 'MISSING'}: {name}")
    print(f"{'OK' if report['google_cloud_location_valid'] else 'INVALID'}: GOOGLE_CLOUD_LOCATION")
    print("READY" if report["ready"] else "NOT READY")
    return 0 if report["ready"] else 2


if __name__ == "__main__":
    raise SystemExit(main())
