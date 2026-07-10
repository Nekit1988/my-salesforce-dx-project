/**
 * Queueable Apex class that bridges a single inbound Telegram message to the
 *              Agentforce Agent API and relays the agent's reply back to the user via
 *              Telegram. Orchestrates: start session -> send message -> end session,
 *              then sends the reply through TelegramService. Any failure along the way
 *              is caught and a friendly fallback message is sent to the user instead.
 *
 * @example
 * // Enqueue the job
 * System.enqueueJob(new TelegramBotQueueable(chatId, userText));
 */
public with sharing class TelegramBotQueueable implements Queueable, Database.AllowsCallouts {
  private static final Integer FIRST_SEQUENCE_ID = 1;
  private static final String FALLBACK_MESSAGE = 'Sorry, something went wrong while processing your message. Please try again later.';

  private final Long chatId;
  private final String userText;

  /**
   * Creates a new queueable job that forwards a Telegram message to the Agentforce agent.
   * @param chatId The Telegram chat Id to reply to
   * @param userText The inbound message text from the Telegram user
   */
  public TelegramBotQueueable(Long chatId, String userText) {
    this.chatId = chatId;
    this.userText = userText;
  }

  /**
   * Executes the Agent API session lifecycle and relays the reply to Telegram.
   * @param context The queueable context
   */
  public void execute(QueueableContext context) {
    try {
      Telegram_Settings__c settings = Telegram_Settings__c.getOrgDefaults();
      String sessionId = AgentApiService.startSession(
        settings.Agent_Id__c,
        settings.Domain_Url__c
      );
      String agentReply;
      try {
        agentReply = AgentApiService.sendMessage(
          sessionId,
          this.userText,
          FIRST_SEQUENCE_ID
        );
      } finally {
        AgentApiService.endSession(sessionId);
      }
      TelegramService.sendMessage(this.chatId, agentReply);
    } catch (Exception e) {
      System.debug(
        LoggingLevel.ERROR,
        'TelegramBotQueueable failed for chatId ' +
          this.chatId +
          ': ' +
          e.getMessage()
      );
      sendFallbackMessage();
    }
  }

  private void sendFallbackMessage() {
    try {
      TelegramService.sendMessage(this.chatId, FALLBACK_MESSAGE);
    } catch (Exception e) {
      System.debug(
        LoggingLevel.ERROR,
        'TelegramBotQueueable failed to send fallback message to chatId ' +
          this.chatId +
          ': ' +
          e.getMessage()
      );
    }
  }
}
