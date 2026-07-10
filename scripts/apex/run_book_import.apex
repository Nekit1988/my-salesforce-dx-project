Id jobId = Database.executeBatch(new BookImportBatch('science_fiction', 50, 2), 1);
System.debug(LoggingLevel.INFO, 'BookImportBatch started: ' + jobId);
