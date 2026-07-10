/**
 * REST endpoint that receives Telegram Bot API webhook updates, extracts the
 *              chat Id and message text, and enqueues a TelegramBotQueueable to forward
 *              the message to the Agentforce agent. Always responds quickly with HTTP 200
 *              (Telegram retries on non-200 responses) and never throws.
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
   * Handles an inbound Telegram update payload.
   */
  @HttpPost
  global static void handleUpdate() {
    RestContext.response.statusCode = 200;
    try {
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

      System.enqueueJob(
        new TelegramBotQueueable(
          telegramUpdate.message.chat.id,
          telegramUpdate.message.text
        )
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
