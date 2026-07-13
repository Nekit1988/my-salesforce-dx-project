/**
 * Tests for TelegramInboundProcessor covering the full batch happy path (Agent API
 *              session lifecycle + Telegram reply) and the per-record error path, using a
 *              combined HttpCalloutMock that routes by endpoint across the Agent API and
 *              Telegram Bot API.
 */
@IsTest
private class TelegramInboundProcessorTest {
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

    insert new Telegram_Inbound__c(
      Chat_Id__c = '123456789',
      Message_Text__c = 'What is my order status?',
      Status__c = 'New'
    );
  }

  @IsTest
  static void shouldMarkDoneAndPopulateReply_WhenFullFlowSucceeds() {
    Test.setMock(HttpCalloutMock.class, new BridgeMultiMock());

    Test.startTest();
    Database.executeBatch(new TelegramInboundProcessor(), 5);
    Test.stopTest();

    Telegram_Inbound__c processed = [
      SELECT Status__c, Agent_Reply__c, Error__c
      FROM Telegram_Inbound__c
      LIMIT 1
    ];
    Assert.areEqual(
      'Done',
      processed.Status__c,
      'Status should be Done when the full flow succeeds'
    );
    Assert.areEqual(
      'Hello from agent',
      processed.Agent_Reply__c,
      'Agent_Reply__c should be populated with the agent reply'
    );
    Assert.isNull(
      processed.Error__c,
      'Error__c should remain blank on success'
    );
  }

  @IsTest
  static void shouldMarkError_WhenAgentApiSessionFails() {
    BridgeMultiMock mock = new BridgeMultiMock();
    mock.sessionStatusCode = 500;
    Test.setMock(HttpCalloutMock.class, mock);

    Test.startTest();
    Database.executeBatch(new TelegramInboundProcessor(), 5);
    Test.stopTest();

    Telegram_Inbound__c processed = [
      SELECT Status__c, Agent_Reply__c, Error__c
      FROM Telegram_Inbound__c
      LIMIT 1
    ];
    Assert.areEqual(
      'Error',
      processed.Status__c,
      'Status should be Error when the Agent API session call fails'
    );
    Assert.isNotNull(
      processed.Error__c,
      'Error__c should capture the failure reason'
    );
  }

  @IsTest
  static void shouldMarkError_WhenAgentApiSendMessageFails() {
    BridgeMultiMock mock = new BridgeMultiMock();
    mock.messagesStatusCode = 400;
    Test.setMock(HttpCalloutMock.class, mock);

    Test.startTest();
    Database.executeBatch(new TelegramInboundProcessor(), 5);
    Test.stopTest();

    Telegram_Inbound__c processed = [
      SELECT Status__c, Error__c
      FROM Telegram_Inbound__c
      LIMIT 1
    ];
    Assert.areEqual(
      'Error',
      processed.Status__c,
      'Status should be Error when sendMessage fails'
    );
    Assert.isNotNull(
      processed.Error__c,
      'Error__c should capture the failure reason'
    );
  }

  @IsTest
  static void shouldScheduleSuccessfully_AndInvokeExecuteWithoutError() {
    Test.setMock(HttpCalloutMock.class, new BridgeMultiMock());

    Test.startTest();
    String jobId = System.schedule(
      'Telegram Inbound Processor Test',
      '0 0 0 15 3 ? 2099',
      new TelegramInboundProcessor()
    );
    Test.stopTest();

    CronTrigger job = [
      SELECT Id, CronExpression, State
      FROM CronTrigger
      WHERE Id = :jobId
    ];
    Assert.isNotNull(
      job,
      'Scheduling should create a CronTrigger for TelegramInboundProcessor'
    );
  }
}
