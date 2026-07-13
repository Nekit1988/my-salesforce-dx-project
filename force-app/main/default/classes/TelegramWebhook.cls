/**
 * REST endpoint that receives Telegram Bot API webhook updates, extracts the
 *              chat Id and message text, and inserts a Telegram_Inbound__c record for
 *              later asynchronous processing. Runs as the public guest user, which is
 *              blocked from making authenticated callouts, so this endpoint performs a
 *              DML insert ONLY -- no callout. A separate processor (TelegramInboundProcessor)
 *              running as a real/system user picks up New records and calls the
 *              Agentforce Agent API + Telegram Bot API. Always responds quickly with
 *              HTTP 200 (Telegram retries on non-200 responses) and never throws.
 *
 * Base URL: /services/apexrest/telegram/
 */
@RestResource(urlMapping='/telegram/*')
global with sharing class TelegramWebhook {
  private class TelegramUpdate {
    TelegramMessage message;
  }

  private class TelegramMessage {
    TelegramChat chat;
    String text;
  }

  private class TelegramChat {
    Long id;
  }

  /**
   * Handles an inbound Telegram update payload by inserting a Telegram_Inbound__c
   * record for asynchronous processing. Performs no callouts.
   */
  @HttpPost
  global static void handleUpdate() {
    RestContext.response.statusCode = 200;
    try {
      // Verify the request actually came from Telegram: when a webhook secret is
      // configured, Telegram echoes it in the X-Telegram-Bot-Api-Secret-Token
      // header on every call. Reject anything that doesn't match (still 200 so
      // Telegram doesn't retry, but skip processing).
      String expectedSecret = Telegram_Settings__c.getOrgDefaults()
        ?.Webhook_Secret__c;
      if (String.isNotBlank(expectedSecret)) {
        String providedSecret = RestContext.request?.headers?.get(
          'X-Telegram-Bot-Api-Secret-Token'
        );
        if (providedSecret != expectedSecret) {
          System.debug(
            LoggingLevel.WARN,
            'TelegramWebhook: rejected request with missing/invalid secret token.'
          );
          return;
        }
      }

      String requestBody = RestContext.request?.requestBody?.toString();
      if (String.isBlank(requestBody)) {
        return;
      }

      TelegramUpdate telegramUpdate = (TelegramUpdate) JSON.deserialize(
        requestBody,
        TelegramUpdate.class
      );
      if (
        telegramUpdate?.message?.chat?.id == null ||
        String.isBlank(telegramUpdate.message.text)
      ) {
        return;
      }

      insert new Telegram_Inbound__c(
        Chat_Id__c = String.valueOf(telegramUpdate.message.chat.id),
        Message_Text__c = telegramUpdate.message.text,
        Status__c = 'New'
      );
    } catch (Exception e) {
      System.debug(
        LoggingLevel.ERROR,
        'TelegramWebhook failed to process update: ' + e.getMessage()
      );
    } finally {
      RestContext.response.statusCode = 200;
    }
  }
}
