# Retenio

## Private TestFlight voice configuration

The private family build intentionally includes an extractable OpenAI key. Keep
TestFlight access restricted; this is not the configuration for public distribution.

In App Store Connect → Retenio → Xcode Cloud, edit the workflow that archives and
uploads builds to TestFlight. Under **Environment**, add `OPENAI_API_KEY`, paste
the key, and mark it **Secret / Keep value redacted**. Save the workflow. Configure
this secret only on the trusted release workflow, not pull-request workflows.
Alternatively, add it under **Settings → Shared Environment Variables**, mark it
secret, and select the archive workflow (currently **Default**) before saving.

The executable `ci_scripts/ci_post_clone.sh` hook runs automatically. For archive
actions it launches the Bun/TypeScript helper, installing Bun 1.4.5 if necessary.
The helper generates the Git-ignored `retenio/LocalVoiceConfiguration.plist`
before Xcode discovers app resources. Missing or blank keys fail the archive
rather than uploading a build with unavailable voice. Other actions skip this step.
No package install is needed, and no key is printed or passed in command arguments.

After merging this setup, run the archive workflow again and install the new
TestFlight build. Older builds cannot acquire the configuration retroactively.
Local Xcode builds continue to use your existing local plist.

Validate the build helper without a real credential: `bun test ci_scripts`.
