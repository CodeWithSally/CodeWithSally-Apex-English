//Id type
Account accountValue = new Account(Name='Testing Account 22');
insert accountValue; //DML
Id codeWithSallyTestId=accountValue.Id;
System.debug('Id Value : '+codeWithSallyTestId);
