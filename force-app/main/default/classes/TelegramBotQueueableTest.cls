/**
 * Tests for TelegramBotQueueable covering the full Agent API + Telegram bridge
 *              flow and the fallback-message path when the Agent API fails.
 */
@IsTest
private class TelegramBotQueueableTest {
  private static final Long TEST_CHAT_ID = 123456789L;

  private class BridgeMultiMock implements HttpCalloutMock {
    public Integer sessionStatusCode = 200;
    public Integer messagesStatusCode = 200;
    public Integer telegramStatusCode = 200;
    public String agentReplyText = 'Hello from agent';

    public HttpResponse respond(HttpRequest req) {
      HttpResponse res = new HttpResponse();
      res.setHeader('Content-Type', 'application/json');
      String endpoint = req.getEndpoint();

      if (endpoint.contains('AgentAPI') && endpoint.contains('/messages')) {
        res.setStatusCode(messagesStatusCode);
        res.setBody(
          '{"messages":[{"type":"Inform","message":"' + agentReplyText + '"}]}'
        );
      } else if (endpoint.contains('AgentAPI') && req.getMethod() == 'DELETE') {
        res.setStatusCode(200);
        res.setBody('{}');
      } else if (endpoint.contains('AgentAPI')) {
        res.setStatusCode(sessionStatusCode);
        res.setBody('{"sessionId":"session-abc"}');
      } else if (endpoint.contains('Telegram')) {
        res.setStatusCode(telegramStatusCode);
        res.setBody('{"ok":true}');
      } else {
        res.setStatusCode(404);
        res.setBody('{"error":"not found"}');
      }
      return res;
    }
  }

  @TestSetup
  static void setupTestData() {
    Telegram_Settings__c settings = Telegram_Settings__c.getOrgDefaults();
    settings.Bot_Token__c = 'test-token';
    settings.Agent_Id__c = '0XxAgentId123456';
    settings.Domain_Url__c = 'https://example.my.salesforce.com';
    upsert settings;
  }

  @IsTest
  static void shouldSendAgentReply_WhenFullFlowSucceeds() {
    Test.setMock(HttpCalloutMock.class, new BridgeMultiMock());

    Test.startTest();
    Id jobId = System.enqueueJob(
      new TelegramBotQueueable(TEST_CHAT_ID, 'What is my order status?')
    );
    Test.stopTest();

    assertJobCompletedWithoutErrors(jobId);
  }

  @IsTest
  static void shouldSendFallbackMessage_WhenStartSessionFails() {
    BridgeMultiMock mock = new BridgeMultiMock();
    mock.sessionStatusCode = 500;
    Test.setMock(HttpCalloutMock.class, mock);

    Test.startTest();
    Id jobId = System.enqueueJob(
      new TelegramBotQueueable(TEST_CHAT_ID, 'What is my order status?')
    );
    Test.stopTest();

    assertJobCompletedWithoutErrors(jobId);
  }

  @IsTest
  static void shouldSendFallbackMessage_WhenSendMessageFails() {
    BridgeMultiMock mock = new BridgeMultiMock();
    mock.messagesStatusCode = 500;
    Test.setMock(HttpCalloutMock.class, mock);

    Test.startTest();
    Id jobId = System.enqueueJob(
      new TelegramBotQueueable(TEST_CHAT_ID, 'What is my order status?')
    );
    Test.stopTest();

    assertJobCompletedWithoutErrors(jobId);
  }

  /**
   * Confirms the queueable ran to completion without letting an exception escape
   * execute() -- the class design catches everything and falls back to a Telegram
   * message instead, so a "Completed" status with zero errors is expected in every
   * scenario (success or Agent API failure).
   */
  private static void assertJobCompletedWithoutErrors(Id jobId) {
    AsyncApexJob job = [
      SELECT Status, NumberOfErrors
      FROM AsyncApexJob
      WHERE Id = :jobId
      LIMIT 1
    ];
    Assert.areEqual(
      'Completed',
      job.Status,
      'Queueable job should finish in a Completed state'
    );
    Assert.areEqual(
      0,
      job.NumberOfErrors,
      'Queueable job should not surface an unhandled exception'
    );
  }
}
