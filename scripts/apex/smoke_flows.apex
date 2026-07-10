Flow.Interview find = Flow.Interview.createInterview('Find_Books', new Map<String, Object>{ 'searchText' => 'a' });
find.start();
List<Book__c> found = (List<Book__c>) find.getVariableValue('foundBooks');
System.debug(LoggingLevel.INFO, 'Find_Books returned ' + (found == null ? 0 : found.size()) + ' books');

Flow.Interview create = Flow.Interview.createInterview('Create_Book', new Map<String, Object>{
    'title' => 'Flow Smoke Test', 'author' => 'Tester', 'isbn' => '9999999999999', 'subject' => 'testing'
});
create.start();
System.debug(LoggingLevel.INFO, 'Create_Book created ' + create.getVariableValue('createdBookId'));
