# Architecture

The macOS menu app runs the bundled Python service in isolated mode. The private stdin/stdout channel carries lifecycle events, pairing codes, device permission changes, push requests and AI approvals. It is separate from the mobile HTTPS API. No personal signing settings are needed for the Mac build.

| Surface | Contract |
|---|---|
| Discovery | Bonjour _branchpocket._tcp on port 8876. Pair only on a trusted network. |
| Pairing | POST /v1/pair exchanges a one-time code for a token. Every other network route requires a bearer token. |
| Library | GET /v1/repositories supports overview and summary queries. A summary batch accepts up to 32 IDs. Paths are checked again before use. |
| Details | GET /v1/repositories/{id}, then /diff or /commits/{sha}. Read-only phones receive no write revision. |
| Writes | POST /v1/repositories/{id}/operations requires device permission and a current revision. Writes are serialized. Other Git processes on the Mac are independent. Refresh after timeouts before trying again. |
| Groups | GET /v1/groups reads the shared document. PUT requires write access and a matching revision. |
| AI | Optional /ai/chat, /ai/explain, /ai/overview and /ai/commit-message use reviewed model requests. /ai/execute uses the structured Git action list and checks write permission per step. |
| Notifications | POST /v1/push registers or clears the paired device’s APNs token. Widgets read local snapshots only. |

The Mac app and iOS app share an XcodeGen spec. Run xcodegen generate after changing project.yml, then review the generated plist, entitlement and project files. Android uses Gradle and Kotlin. The server uses only the Python standard library plus local Git and OpenSSL tools.
