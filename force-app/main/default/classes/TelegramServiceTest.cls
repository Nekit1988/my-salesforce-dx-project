/**
 * Tests for TelegramService.sendMessage against a mocked Telegram Bot API endpoint.
 */
@IsTest
private class TelegramServiceTest {
  private class TelegramMultiMock implements HttpCalloutMock {
    public Integer statusCode = 200;
    public String body = '{"ok":true}';

    public HttpResponse respond(HttpRequest req) {
      HttpResponse res = new HttpResponse();
      res.setHeader('Content-Type', 'application/json');
      res.setStatusCode(statusCode);
      res.setBody(body);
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
  static void shouldSendMessage_WhenCalloutSucceeds() {
    Test.setMock(HttpCalloutMock.class, new TelegramMultiMock());

    Test.startTest();
    TelegramService.sendMessage(123456789L, 'Hello there');
    Integer calloutsMade = Limits.getCallouts();
    Test.stopTest();

    Assert.areEqual(
      1,
      calloutsMade,
      'sendMessage should make exactly one callout on success'
    );
  }

  @IsTest
  static void shouldThrowException_WhenCalloutFails() {
    TelegramMultiMock mock = new TelegramMultiMock();
    mock.statusCode = 400;
    mock.body = '{"ok":false,"description":"Bad Request"}';
    Test.setMock(HttpCalloutMock.class, mock);

    Test.startTest();
    try {
      TelegramService.sendMessage(123456789L, 'Hello there');
      Assert.fail('Expected TelegramException to be thrown');
    } catch (TelegramService.TelegramException e) {
      Assert.isTrue(
        e.getMessage().contains('400'),
        'Exception message should include the HTTP status code'
      );
    }
    Test.stopTest();
  }

  @IsTest
  static void shouldThrowException_WhenBotTokenNotConfigured() {
    Telegram_Settings__c settings = Telegram_Settings__c.getOrgDefaults();
    settings.Bot_Token__c = null;
    upsert settings;
    Test.setMock(HttpCalloutMock.class, new TelegramMultiMock());

    Test.startTest();
    try {
      TelegramService.sendMessage(123456789L, 'Hello there');
      Assert.fail('Expected TelegramException to be thrown');
    } catch (TelegramService.TelegramException e) {
      Assert.isTrue(
        e.getMessage().contains('bot token'),
        'Exception message should indicate a missing bot token'
      );
      Assert.areEqual(
        0,
        Limits.getCallouts(),
        'No callout should be made when the bot token is missing'
      );
    }
    Test.stopTest();
  }
}
