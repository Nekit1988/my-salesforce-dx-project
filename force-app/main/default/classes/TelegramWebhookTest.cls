/**
 * Tests for TelegramWebhook.handleUpdate covering full update parsing (which
 *              enqueues TelegramBotQueueable) and the guard clauses for missing data.
 */
@IsTest
private class TelegramWebhookTest {
  private class BridgeMultiMock implements HttpCalloutMock {
    public HttpResponse respond(HttpRequest req) {
      HttpResponse res = new HttpResponse();
      res.setHeader('Content-Type', 'application/json');
      String endpoint = req.getEndpoint();

      if (endpoint.contains('AgentAPI') && endpoint.contains('/messages')) {
        res.setStatusCode(200);
        res.setBody(
          '{"messages":[{"type":"Inform","message":"Hello from agent"}]}'
        );
      } else if (endpoint.contains('AgentAPI') && req.getMethod() == 'DELETE') {
        res.setStatusCode(200);
        res.setBody('{}');
      } else if (endpoint.contains('AgentAPI')) {
        res.setStatusCode(200);
        res.setBody('{"sessionId":"session-abc"}');
      } else if (endpoint.contains('Telegram')) {
        res.setStatusCode(200);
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

  private static RestRequest buildRequest(String body) {
    RestRequest req = new RestRequest();
    req.requestURI = '/services/apexrest/telegram/';
    req.httpMethod = 'POST';
    req.requestBody = Blob.valueOf(body);
    return req;
  }

  @IsTest
  static void shouldEnqueueJobAndReturn200_WhenUpdateHasChatAndText() {
    String updateJson =
      '{"update_id":1,"message":{"message_id":1,"chat":{"id":123456789,"type":"private"},' +
      '"text":"Hello bot"}}';
    RestContext.request = buildRequest(updateJson);
    RestContext.response = new RestResponse();
    Test.setMock(HttpCalloutMock.class, new BridgeMultiMock());

    Test.startTest();
    TelegramWebhook.handleUpdate();
    Test.stopTest();

    Assert.areEqual(
      200,
      RestContext.response.statusCode,
      'Should always return HTTP 200 to Telegram'
    );
    Assert.areEqual(
      1,
      countQueueableJobs(),
      'A TelegramBotQueueable job should have been enqueued and run'
    );
  }

  @IsTest
  static void shouldReturn200AndSkipEnqueue_WhenMessageMissing() {
    String updateJson = '{"update_id":2}';
    RestContext.request = buildRequest(updateJson);
    RestContext.response = new RestResponse();
    Test.setMock(HttpCalloutMock.class, new BridgeMultiMock());

    Test.startTest();
    TelegramWebhook.handleUpdate();
    Test.stopTest();

    Assert.areEqual(
      200,
      RestContext.response.statusCode,
      'Should return HTTP 200 even without a message'
    );
    Assert.areEqual(
      0,
      countQueueableJobs(),
      'No job should be enqueued when the message is missing'
    );
  }

  @IsTest
  static void shouldReturn200AndSkipEnqueue_WhenTextMissing() {
    String updateJson = '{"update_id":3,"message":{"message_id":2,"chat":{"id":123456789,"type":"private"}}}';
    RestContext.request = buildRequest(updateJson);
    RestContext.response = new RestResponse();
    Test.setMock(HttpCalloutMock.class, new BridgeMultiMock());

    Test.startTest();
    TelegramWebhook.handleUpdate();
    Test.stopTest();

    Assert.areEqual(
      200,
      RestContext.response.statusCode,
      'Should return HTTP 200 even without message text'
    );
    Assert.areEqual(
      0,
      countQueueableJobs(),
      'No job should be enqueued when text is missing'
    );
  }

  @IsTest
  static void shouldReturn200_WhenRequestBodyBlank() {
    RestContext.request = buildRequest('');
    RestContext.response = new RestResponse();

    Test.startTest();
    TelegramWebhook.handleUpdate();
    Test.stopTest();

    Assert.areEqual(
      200,
      RestContext.response.statusCode,
      'Should return HTTP 200 even with an empty body'
    );
  }

  @IsTest
  static void shouldReturn200_WhenBodyIsMalformedJson() {
    RestContext.request = buildRequest('{not-valid-json');
    RestContext.response = new RestResponse();

    Test.startTest();
    TelegramWebhook.handleUpdate();
    Test.stopTest();

    Assert.areEqual(
      200,
      RestContext.response.statusCode,
      'Should return HTTP 200 even when JSON is malformed'
    );
  }

  /**
   * Counts AsyncApexJob records for TelegramBotQueueable created (and, via
   * Test.stopTest, synchronously executed) during the current test method.
   */
  private static Integer countQueueableJobs() {
    return [
      SELECT COUNT()
      FROM AsyncApexJob
      WHERE ApexClass.Name = 'TelegramBotQueueable'
    ];
  }
}
