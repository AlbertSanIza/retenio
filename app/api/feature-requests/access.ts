import { createHash, timingSafeEqual } from 'node:crypto'

export function featureRequestAccess(request: Request) {
    const { FEATURE_REQUEST_INVITE, T3_MCP_URL, T3_MCP_ACCESS_TOKEN, T3_FEATURE_REQUEST_THREAD_ID } = process.env
    const authorization = request.headers.get('Authorization')
    if (!authorization || !FEATURE_REQUEST_INVITE || FEATURE_REQUEST_INVITE.length < 32) return

    const digest = (value: string) => createHash('sha256').update(value).digest()
    if (!timingSafeEqual(digest(authorization), digest(`Bearer ${FEATURE_REQUEST_INVITE}`))) return

    const url = URL.parse(T3_MCP_URL ?? '')
    if (url?.protocol === 'https:' && T3_MCP_ACCESS_TOKEN && T3_FEATURE_REQUEST_THREAD_ID) {
        return { url, token: T3_MCP_ACCESS_TOKEN, threadId: T3_FEATURE_REQUEST_THREAD_ID }
    }
}
