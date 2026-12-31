# Salesforce Apex: Variables & Primitive Data Types - Part 2

## 🚀 Overview
Session 3 of the Beginners series. This session finishes the primitive data types:
✔ **Boolean**: only `true` or `false`, and how a comparison gives you one
✔ Reading an error message: `Illegal assignment from String to Boolean`
✔ **Date**: a day, with no time, and `addDays`, `addMonths`, `addYears`
✔ **DateTime**: a day and a time, printed in UTC, and `format()` for your own time zone
✔ **Time**: a time of the day, with no date and no time zone
✔ **ID**: created by Salesforce when a record is inserted

## 🔥 Live Code Examples in This Session
Run each file in the Developer Console (Debug, Open Execute Anonymous Window), tick **Open Log**, then **Debug Only**.

| File | What it shows | Debug output in the session |
|---|---|---|
| `01_Boolean.apex` | A Boolean that starts as `false`, then takes the result of `3>2` | `Value: false`, `Updated Value: true` |
| `02_BooleanEquality.apex` | `==` asks "are they equal?" | `Value: false`, `Updated Value: false` |
| `03_BooleanCompareText.apex` | Compare two Strings. **Try it:** change `'Hannah'` to `'Sally'` and run it again | `isSameName: false`, then `isSameName: true` |
| `04_Date.apex` | `Date.today()` and `addDays(7)`. **Try it:** use `addMonths(7)` | `2024-01-28 00:00:00`, `2024-02-04 00:00:00` |
| `05_DateAddYears.apex` | `addYears(1)` | `2024-01-28 00:00:00`, `2025-01-28 00:00:00` |
| `06_DateTime.apex` | `DateTime.now()` prints in UTC, `format()` prints in your time zone. **Try it:** change the time zone of your user and run it again | `2024-01-29 01:18:53`, `2024-01-28, 8:18 p.m.` |
| `07_Time.apex` | `Time.newInstance(hour, minutes, seconds, milliseconds)` | `14:30:00.000Z` |
| `08_Id.apex` | Insert an account, then read the ID Salesforce gave it (it creates a record in your org) | `001Hr00001wPzk7IAC` (yours will be different) |
| `09_IdInvalid_TryIt.apex` | **Try it:** give an ID variable a text you made up, and read the error | `Invalid id: 222223` |

Dates, times and IDs will be different when you run the files.

## 📝 Homework
1. Store a salary of 101.56 in a variable and print it.
2. Store your age in a variable and print it.
3. Store `hello Hola Too My Session!` in a variable, then use String methods to turn it into `Hello to Code With Sally session.` and print it.
4. Create a Boolean variable, use a comparison operator to set it to true or false, and print it.
5. Use the Date methods to print the date in 3 months from today.

## 📌 Resources
🎥 **Watch the Full Session on YouTube**: [https://youtu.be/W5EEpKVN5Sc](https://youtu.be/W5EEpKVN5Sc)
📖 **Primitive Data Types guide**: [https://codewithsally.com/beginners-guide/salesforce-primitive-data-types-guide-beginners/](https://codewithsally.com/beginners-guide/salesforce-primitive-data-types-guide-beginners/)
🔗 **More Salesforce Apex Tutorials**: [https://codewithsally.com/](https://codewithsally.com/)
