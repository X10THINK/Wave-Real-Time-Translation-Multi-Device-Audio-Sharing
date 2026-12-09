#!/usr/bin/env python3
"""A-preservation and B-style Live Translate auth static source checks only."""
from pathlib import Path
import hashlib,json,sys
r=Path(__file__).resolve().parents[1]
manifest=json.loads((r/'docs/BUILD16_A_UI_B_AUTH_MERGE_MANIFEST.json').read_text())
checks={}
for path,expected in manifest['preserved_A_sha256'].items():
 file=r/path
 checks['preserved:'+path]=file.is_file() and hashlib.sha256(file.read_bytes()).hexdigest()==expected
app=(r/'lib/app.dart').read_text()
flow=(r/'lib/features/session_flow/flow_coordinator.dart').read_text()
login=(r/'lib/features/auth/presentation/views/login_screen.dart').read_text()
settings=(r/'lib/features/settings/presentation/settings_screen.dart').read_text()
repo=(r/'lib/features/auth/data/repositories/supabase_auth_repository.dart').read_text()
config=(r/'lib/features/translation/data/config/translation_configuration.dart').read_text()
checks.update({
 'app-auth-scope': 'AuthScope(' in app and 'AuthViewModel(SupabaseAuthRepository())' in app,
 'home-no-global-gate': 'if (controller.introCompleted)' in app and "_showHome();" in app and 'if (auth != null && !auth.authenticated)' not in app,
 'translation-start-gate': 'feature == WaveFeature.translation &&' in flow and '!await _requireTranslationLogin(context)' in flow,
 'translation-reentry-gate': '_resumeOrStartTranslation(' in flow and '_resumeTranslationAfterLogin(' in flow,
 'audio-not-gated': 'if (feature == WaveFeature.translation)' in flow and 'if (feature == WaveFeature.audio)' in flow,
 'guest-rejected': 'auth.hasFullAccount' in flow and '!widget.viewModel.hasFullAccount' in login and 'forTranslation: true' in flow,
 'google-login': 'signInWithGoogle' in login and 'signInWithOAuth(' in repo,
 'email-account-creation': 'sendEmailLink' in login and 'shouldCreateUser: true' in repo,
 'settings-real-account': 'AuthScope.maybeOf(context)' in settings and 'auth.signOut()' in settings,
 'translation-supabase': "defaultValue: 'supabase'" in config,
 'A-room-authorization-preserved': 'roomProof' in (r/'lib/features/translation_chat/data/repositories/supabase_chat_message_repository.dart').read_text(),
 'deep-link-configured': 'android:host="login-callback"' in (r/'android/app/src/main/AndroidManifest.xml').read_text(),
})
fail=[k for k,v in checks.items() if not v]
print(f'{len(checks)-len(fail)}/{len(checks)} source-integrity/flow assertions pass')
if fail:
 for k in fail:print('FAIL',k)
 sys.exit(1)
print('PASS: Source A preserved outside six authorized files; B-style Translation login/signup gate present')
