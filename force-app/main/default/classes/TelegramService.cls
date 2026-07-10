/**
 * Client for the Telegram Bot API `sendMessage` operation, using the
 *              `Telegram` Named Credential and the bot token stored on
 *              `Telegram_Settings__c` org defaults.
 */
public with sharing class TelegramService {
  /**
   * Signals a non-2xx response from the Telegram Bot API or a missing bot token.
   */
  public class TelegramException extends Exception {
  }

  private static final String CONTENT_TYPE_HEADER = 'Content-Type';
  private static final String CONTENT_TYPE_JSON = 'application/json';
  private static final Integer CALLOUT_TIMEOUT_MS = 60000;

  /**
   * Sends a text message to a Telegram chat via the bot API.
   * @param chatId The Telegram chat Id to send the message to
   * @param text The message text to send
   * @throws TelegramException when the bot token is not configured or the callout does not return 2xx
   * @example
   * TelegramService.sendMessage(123456789L, 'Hello from Agentforce!');
   */
  public static void sendMessage(Long chatId, String text) {
    String botToken = Telegram_Settings__c.getOrgDefaults().Bot_Token__c;
    if (String.isBlank(botToken)) {
      throw new TelegramException(
        'Telegram bot token is not configured on Telegram_Settings__c.'
      );
    }

    Map<String, Object> requestBody = new Map<String, Object>{
      'chat_id' => chatId,
      'text' => text
    };

    HttpRequest req = new HttpRequest();
    req.setEndpoint('callout:Telegram/bot' + botToken + '/sendMessage');
    req.setMethod('POST');
    req.setHeader(CONTENT_TYPE_HEADER, CONTENT_TYPE_JSON);
    req.setBody(JSON.serialize(requestBody));
    req.setTimeout(CALLOUT_TIMEOUT_MS);

    HttpResponse res = new Http().send(req);
    if (res.getStatusCode() < 200 || res.getStatusCode() >= 300) {
      throw new TelegramException(
        'Telegram sendMessage failed with status ' +
          res.getStatusCode() +
          ': ' +
          res.getBody()
      );
    }
  }
}
