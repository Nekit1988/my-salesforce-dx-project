@IsTest
public class OpenLibraryMock implements HttpCalloutMock {
    private final Integer status;
    private final String body;

    public OpenLibraryMock(Integer status, String body) {
        this.status = status;
        this.body = body;
    }

    public HttpResponse respond(HttpRequest req) {
        HttpResponse res = new HttpResponse();
        res.setStatusCode(status);
        res.setHeader('Content-Type', 'application/json');
        res.setBody(body);
        return res;
    }

    public static String sampleBody() {
        return '{"numFound":3,"docs":[' +
            '{"title":"Dune","author_name":["Frank Herbert"],"isbn":["9780441172719","0441172717"]},' +
            '{"title":"Neuromancer","author_name":["William Gibson"],"isbn":["9780441569595"]},' +
            '{"title":"No ISBN Book","author_name":["Anon"]}' +
            ']}';
    }
}
