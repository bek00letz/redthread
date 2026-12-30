using DocumentFormat.OpenXml;
using DocumentFormat.OpenXml.Packaging;
using DocumentFormat.OpenXml.Validation;

var files = Directory.GetFiles(args[0], "*.docx").Order().ToArray();
var problems = 0;
foreach (var file in files)
{
    using var document = WordprocessingDocument.Open(file, false);
    foreach (var version in new[] { FileFormatVersions.Office2010, FileFormatVersions.Microsoft365 })
    {
        foreach (var error in new OpenXmlValidator(version).Validate(document).Take(10))
        {
            problems++;
            Console.WriteLine($"{Path.GetFileName(file)} ({version}): {error.Description}\n  {error.Part?.Uri} {error.Path?.XPath}");
        }
    }
}
Console.WriteLine($"{files.Length} files checked, {problems} problems found.");
return files.Length > 0 && problems == 0 ? 0 : 1;
