/**
 * Tests for TelegramWebhook.handleUpdate covering full update parsing (which
 *              inserts a Telegram_Inbound__c record) and the guard clauses for missing
 *              data. No callouts occur in this endpoint, so no HttpCalloutMock is needed.
 */
@IsTest
private class TelegramWebhookTest {
  private static RestRequest buildRequest(String body) {
    RestRequest req = new RestRequest();
    req.requestURI = '/services/apexrest/telegram/';
    req.httpMethod = 'POST';
    req.requestBody = Blob.valueOf(body);
    return req;
  }

  @IsTest
  static void shouldSkipInsert_WhenSecretConfiguredButHeaderMissingOrWrong() {
    Telegram_Settings__c settings = Telegram_Settings__c.getOrgDefaults();
    settings.Webhook_Secret__c = 'expected-secret';
    upsert settings;

    String updateJson =
      '{"update_id":1,"message":{"message_id":1,"chat":{"id":123456789,"type":"private"},' +
      '"text":"Hello bot"}}';
    RestRequest req = buildRequest(updateJson);
    req.headers.put('X-Telegram-Bot-Api-Secret-Token', 'wrong-secret');
    RestContext.request = req;
    RestContext.response = new RestResponse();

    Test.startTest();
    TelegramWebhook.handleUpdate();
    Test.stopTest();

    Assert.areEqual(
      200,
      RestContext.response.statusCode,
      'Should still return HTTP 200 to Telegram even when rejecting'
    );
    Assert.areEqual(
      0,
      [SELECT COUNT() FROM Telegram_Inbound__c],
      'No record should be inserted when the secret token does not match'
    );
  }

  @IsTest
  static void shouldInsert_WhenSecretConfiguredAndHeaderMatches() {
    Telegram_Settings__c settings = Telegram_Settings__c.getOrgDefaults();
    settings.Webhook_Secret__c = 'expected-secret';
    upsert settings;

    String updateJson =
      '{"update_id":1,"message":{"message_id":1,"chat":{"id":123456789,"type":"private"},' +
      '"text":"Hello bot"}}';
    RestRequest req = buildRequest(updateJson);
    req.headers.put('X-Telegram-Bot-Api-Secret-Token', 'expected-secret');
    RestContext.request = req;
    RestContext.response = new RestResponse();

    Test.startTest();
    TelegramWebhook.handleUpdate();
    Test.stopTest();

    Assert.areEqual(
      1,
      [SELECT COUNT() FROM Telegram_Inbound__c],
      'Record should be inserted when the secret token matches'
    );
  }

  @IsTest
  static void shouldInsertInboundRecordAndReturn200_WhenUpdateHasChatAndText() {
    String updateJson =
      '{"update_id":1,"message":{"message_id":1,"chat":{"id":123456789,"type":"private"},' +
      '"text":"Hello bot"}}';
    RestContext.request = buildRequest(updateJson);
    RestContext.response = new RestResponse();

    Test.startTest();
    TelegramWebhook.handleUpdate();
    Test.stopTest();

    Assert.areEqual(
      200,
      RestContext.response.statusCode,
      'Should always return HTTP 200 to Telegram'
    );

    List<Telegram_Inbound__c> inbound = [
      SELECT Chat_Id__c, Message_Text__c, Status__c
      FROM Telegram_Inbound__c
    ];
    Assert.areEqual(
      1,
      inbound.size(),
      'A Telegram_Inbound__c record should have been inserted'
    );
    Assert.areEqual(
      '123456789',
      inbound[0].Chat_Id__c,
      'Chat_Id__c should be stored as text'
    );
    Assert.areEqual(
      'Hello bot',
      inbound[0].Message_Text__c,
      'Message_Text__c should store the inbound message text'
    );
    Assert.areEqual(
      'New',
      inbound[0].Status__c,
      'Status__c should default to New'
    );
  }

  @IsTest
  static void shouldReturn200AndSkipInsert_WhenMessageMissing() {
    String updateJson = '{"update_id":2}';
    RestContext.request = buildRequest(updateJson);
    RestContext.response = new RestResponse();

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
      [SELECT COUNT() FROM Telegram_Inbound__c],
      'No record should be inserted when the message is missing'
    );
  }

  @IsTest
  static void shouldReturn200AndSkipInsert_WhenTextMissing() {
    String updateJson = '{"update_id":3,"message":{"message_id":2,"chat":{"id":123456789,"type":"private"}}}';
    RestContext.request = buildRequest(updateJson);
    RestContext.response = new RestResponse();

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
      [SELECT COUNT() FROM Telegram_Inbound__c],
      'No record should be inserted when text is missing'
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
}
