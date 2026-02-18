/**
 * Telegram message readback via forwardMessage + deleteMessage.
 * Returns the text Telegram actually stored, verified by a second API call.
 */

export type ReadbackResult = {
  text: string;
  forwardedMessageId: number;
  raw: unknown;
  deleted: boolean;
};

export async function readbackMessage(
  token: string,
  chatId: string,
  messageId: number,
): Promise<ReadbackResult> {
  const fwdRes = await fetch(`https://api.telegram.org/bot${token}/forwardMessage`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      chat_id: chatId,
      from_chat_id: chatId,
      message_id: messageId,
    }),
  });

  const fwdData = (await fwdRes.json()) as {
    ok: boolean;
    result?: { message_id: number; text?: string };
    description?: string;
  };

  if (!fwdData.ok || !fwdData.result) {
    throw new Error(`readback forwardMessage failed: ${fwdData.description ?? "unknown error"}`);
  }

  const text = fwdData.result.text ?? "";
  const fwdMsgId = fwdData.result.message_id;

  let deleted = false;
  try {
    const delRes = await fetch(`https://api.telegram.org/bot${token}/deleteMessage`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ chat_id: chatId, message_id: fwdMsgId }),
    });
    const delData = (await delRes.json()) as { ok: boolean };
    deleted = delData.ok;
  } catch {
    // best-effort cleanup
  }

  return { text, forwardedMessageId: fwdMsgId, raw: fwdData, deleted };
}
