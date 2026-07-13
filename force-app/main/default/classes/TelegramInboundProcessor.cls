/**
 * Batchable + Schedulable processor that picks up New Telegram_Inbound__c records
 *              and bridges each one to the Agentforce Agent API, then relays the agent's
 *              reply back to the user via Telegram. Runs as a real/system user (never as
 *              the public guest user), so it is allowed to make authenticated callouts.
 *              Orchestrates per record: mark Processing -> start session -> send message
 *              -> end session -> send Telegram reply -> mark Done. Any failure along the
 *              way is caught per-record, the record is marked Error, and a friendly
 *              fallback message is still attempted via Telegram.
 *
 * @example
 * // Run once, immediately
 * Database.executeBatch(new TelegramInboundProcessor(), 5);
 * @example
 * // Schedule to run periodically
 * System.schedule('Telegram Inbound Processor', '0 * * * * ?', new TelegramInboundProcessor());
 */
public with sharing class TelegramInboundProcessor implements Database.Batchable<SObject>, Database.AllowsCallouts, Database.Stateful, Schedulable {
  private static final Integer FIRST_SEQUENCE_ID = 1;
  private static final String STATUS_PROCESSING = 'Processing';
  private static final String STATUS_DONE = 'Done';
  private static final String STATUS_ERROR = 'Error';
  private static final String FALLBACK_MESSAGE = 'Sorry, something went wrong while processing your message. Please try again later.';
  private static final Integer DEFAULT_BATCH_SCOPE_SIZE = 5;

  /**
   * Queries all Telegram_Inbound__c records awaiting processing.
   * @param bc The batchable context
   * @return A QueryLocator over New Telegram_Inbound__c records
   */
  public Database.QueryLocator start(Database.BatchableContext bc) {
    return Database.getQueryLocator(
      [
        SELECT Id, Chat_Id__c, Message_Text__c
        FROM Telegram_Inbound__c
        WHERE Status__c = 'New'
      ]
    );
  }

  /**
   * Processes a scope of Telegram_Inbound__c records: for each, runs the full
   * Agent API session lifecycle and relays the reply to Telegram.
   * @param bc The batchable context
   * @param scope The Telegram_Inbound__c records to process
   */
  public void execute(Database.BatchableContext bc, List<SObject> scope) {
    Telegram_Settings__c settings = Telegram_Settings__c.getOrgDefaults();
    List<Telegram_Inbound__c> recordsToUpdate = new List<Telegram_Inbound__c>();

    for (SObject sObj : scope) {
      Telegram_Inbound__c record = (Telegram_Inbound__c) sObj;
      record.Status__c = STATUS_PROCESSING;

      try {
        String sessionId = AgentApiService.startSession(
          settings.Agent_Id__c,
          settings.Domain_Url__c
        );
        String agentReply;
        try {
          agentReply = AgentApiService.sendMessage(
            sessionId,
            record.Message_Text__c,
            FIRST_SEQUENCE_ID
          );
        } finally {
          AgentApiService.endSession(sessionId);
        }

        TelegramService.sendMessage(
          Long.valueOf(record.Chat_Id__c),
          agentReply
        );

        record.Agent_Reply__c = agentReply;
        record.Status__c = STATUS_DONE;
      } catch (Exception e) {
        System.debug(
          LoggingLevel.ERROR,
          'TelegramInboundProcessor failed for Telegram_Inbound__c ' +
            record.Id +
            ': ' +
            e.getMessage()
        );
        record.Status__c = STATUS_ERROR;
        record.Error__c = e.getMessage();
        sendFallbackMessage(record.Chat_Id__c);
      }

      recordsToUpdate.add(record);
    }

    if (!recordsToUpdate.isEmpty()) {
      Database.update(recordsToUpdate, false);
    }
  }

  /**
   * No-op finish; present to satisfy the Batchable interface.
   * @param bc The batchable context
   */
  public void finish(Database.BatchableContext bc) {
    System.debug(LoggingLevel.INFO, 'TelegramInboundProcessor batch finished.');
  }

  /**
   * Schedulable entry point: kicks off a batch run over New Telegram_Inbound__c records.
   * @param sc The schedulable context
   */
  public void execute(SchedulableContext sc) {
    Database.executeBatch(new TelegramInboundProcessor(), DEFAULT_BATCH_SCOPE_SIZE);
  }

  private void sendFallbackMessage(String chatId) {
    try {
      TelegramService.sendMessage(Long.valueOf(chatId), FALLBACK_MESSAGE);
    } catch (Exception e) {
      System.debug(
        LoggingLevel.ERROR,
        'TelegramInboundProcessor failed to send fallback message to chatId ' +
          chatId +
          ': ' +
          e.getMessage()
      );
    }
  }
}
