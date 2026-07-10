/**
 * Tests for AgentApiService covering startSession, sendMessage, and endSession
 *              against a multi-endpoint HttpCalloutMock.
 */
@IsTest
private class AgentApiServiceTest {
  private static final String TEST_AGENT_ID = '0XxAgentId123456';
  private static final String TEST_DOMAIN_URL = 'https://example.my.salesforce.com';
  private static final String TEST_SESSION_ID = 'session-123';

  private class AgentApiMultiMock implements HttpCalloutMock {
    public Integer sessionStatusCode = 200;
    public String sessionBody = '{"sessionId":"' + TEST_SESSION_ID + '"}';
    public Integer messagesStatusCode = 200;
    public String messagesBody = '{"messages":[{"type":"Inform","message":"Hello from agent"}]}';
    public Integer deleteStatusCode = 200;

    public HttpResponse respond(HttpRequest req) {
      HttpResponse res = new HttpResponse();
      res.setHeader('Content-Type', 'application/json');
      String endpoint = req.getEndpoint();

      if (endpoint.contains('/messages')) {
        res.setStatusCode(messagesStatusCode);
        res.setBody(messagesBody);
      } else if (req.getMethod() == 'DELETE') {
        res.setStatusCode(deleteStatusCode);
        res.setBody('{}');
      } else if (endpoint.contains('/sessions')) {
        res.setStatusCode(sessionStatusCode);
        res.setBody(sessionBody);
      } else {
        res.setStatusCode(404);
        res.setBody('{"error":"not found"}');
      }
      return res;
    }
  }

  @IsTest
  static void shouldReturnSessionId_WhenStartSessionSucceeds() {
    Test.setMock(HttpCalloutMock.class, new AgentApiMultiMock());

    Test.startTest();
    String sessionId = AgentApiService.startSession(
      TEST_AGENT_ID,
      TEST_DOMAIN_URL
    );
    Test.stopTest();

    Assert.areEqual(
      TEST_SESSION_ID,
      sessionId,
      'Should parse sessionId from the Agent API response'
    );
  }

  @IsTest
  static void shouldThrowException_WhenStartSessionReturnsError() {
    AgentApiMultiMock mock = new AgentApiMultiMock();
    mock.sessionStatusCode = 500;
    mock.sessionBody = '{"error":"Internal Server Error"}';
    Test.setMock(HttpCalloutMock.class, mock);

    Test.startTest();
    try {
      AgentApiService.startSession(TEST_AGENT_ID, TEST_DOMAIN_URL);
      Assert.fail('Expected AgentApiException to be thrown');
    } catch (AgentApiService.AgentApiException e) {
      Assert.isTrue(
        e.getMessage().contains('500'),
        'Exception message should include the HTTP status code'
      );
    }
    Test.stopTest();
  }

  @IsTest
  static void shouldThrowException_WhenStartSessionResponseMissingSessionId() {
    AgentApiMultiMock mock = new AgentApiMultiMock();
    mock.sessionBody = '{}';
    Test.setMock(HttpCalloutMock.class, mock);

    Test.startTest();
    try {
      AgentApiService.startSession(TEST_AGENT_ID, TEST_DOMAIN_URL);
      Assert.fail('Expected AgentApiException to be thrown');
    } catch (AgentApiService.AgentApiException e) {
      Assert.isTrue(
        e.getMessage().contains('sessionId'),
        'Exception message should indicate a missing sessionId'
      );
    }
    Test.stopTest();
  }

  @IsTest
  static void shouldReturnInformMessage_WhenSendMessageSucceeds() {
    Test.setMock(HttpCalloutMock.class, new AgentApiMultiMock());

    Test.startTest();
    String reply = AgentApiService.sendMessage(
      TEST_SESSION_ID,
      'Hello agent',
      1
    );
    Test.stopTest();

    Assert.areEqual(
      'Hello from agent',
      reply,
      'Should return the Inform message text'
    );
  }

  @IsTest
  static void shouldConcatenateInformMessages_WhenMultipleInformEntriesPresent() {
    AgentApiMultiMock mock = new AgentApiMultiMock();
    mock.messagesBody = '{"messages":[{"type":"Inform","message":"Part one"},{"type":"Inform","message":"Part two"}]}';
    Test.setMock(HttpCalloutMock.class, mock);

    Test.startTest();
    String reply = AgentApiService.sendMessage(
      TEST_SESSION_ID,
      'Hello agent',
      1
    );
    Test.stopTest();

    Assert.areEqual(
      'Part one\nPart two',
      reply,
      'Should join all Inform message entries with a newline'
    );
  }

  @IsTest
  static void shouldReturnFirstMessage_WhenNoInformMessagePresent() {
    AgentApiMultiMock mock = new AgentApiMultiMock();
    mock.messagesBody = '{"messages":[{"type":"Other","message":"Fallback text"}]}';
    Test.setMock(HttpCalloutMock.class, mock);

    Test.startTest();
    String reply = AgentApiService.sendMessage(
      TEST_SESSION_ID,
      'Hello agent',
      1
    );
    Test.stopTest();

    Assert.areEqual(
      'Fallback text',
      reply,
      'Should fall back to the first message text when no Inform type is present'
    );
  }

  @IsTest
  static void shouldThrowException_WhenSendMessageReturnsError() {
    AgentApiMultiMock mock = new AgentApiMultiMock();
    mock.messagesStatusCode = 400;
    mock.messagesBody = '{"error":"Bad Request"}';
    Test.setMock(HttpCalloutMock.class, mock);

    Test.startTest();
    try {
      AgentApiService.sendMessage(TEST_SESSION_ID, 'Hello agent', 1);
      Assert.fail('Expected AgentApiException to be thrown');
    } catch (AgentApiService.AgentApiException e) {
      Assert.isTrue(
        e.getMessage().contains('400'),
        'Exception message should include the HTTP status code'
      );
    }
    Test.stopTest();
  }

  @IsTest
  static void shouldNotThrow_WhenEndSessionSucceeds() {
    Test.setMock(HttpCalloutMock.class, new AgentApiMultiMock());

    Test.startTest();
    AgentApiService.endSession(TEST_SESSION_ID);
    Integer calloutsMade = Limits.getCallouts();
    Test.stopTest();

    Assert.areEqual(
      1,
      calloutsMade,
      'endSession should make exactly one callout'
    );
  }

  @IsTest
  static void shouldNotThrow_WhenEndSessionReturnsError() {
    AgentApiMultiMock mock = new AgentApiMultiMock();
    mock.deleteStatusCode = 500;
    Test.setMock(HttpCalloutMock.class, mock);

    Test.startTest();
    AgentApiService.endSession(TEST_SESSION_ID);
    Integer calloutsMade = Limits.getCallouts();
    Test.stopTest();

    Assert.areEqual(
      1,
      calloutsMade,
      'endSession should be best-effort and swallow non-2xx errors'
    );
  }
}
