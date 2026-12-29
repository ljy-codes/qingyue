using System.Diagnostics;
using System.IO;
using System.Net;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Media;
using Microsoft.Win32;
using Qingyue.Core;

namespace Qingyue.Windows;

public partial class MainWindow
{
    private async Task PrintOrExport(EditorTab tab, bool pdf)
    {
        if (pdf)
        {
            var save = new SaveFileDialog { Filter = "PDF 文档|*.pdf", DefaultExt = ".pdf",
                FileName = Path.GetFileNameWithoutExtension(tab.File.Title) + ".pdf" };
            if (Modal(() => save.ShowDialog(this)) == true)
                await ExportPdfToPathAsync(tab, save.FileName, File.Exists(save.FileName));
            return;
        }

        var print = new PrintDialog();
        if (Modal(() => print.ShowDialog()) != true) return;
        FlowDocument doc;
        if (tab.Kind == TextKind.Markdown)
        {
            var preview = new MarkdownPreview(tab.File.Text, 15, Math.Max(200, print.PrintableAreaWidth - 96), tab.File.Path);
            await ReadingClipboard.WaitForImagesAsync(preview);
            doc = preview.Document;
            preview.Document = new FlowDocument();
        }
        else doc = new FlowDocument(new Paragraph(new Run(tab.File.Text)));
        doc.Foreground = Brushes.Black;
        doc.Background = Brushes.White;
        doc.PagePadding = new Thickness(48);
        doc.ColumnWidth = double.PositiveInfinity;
        var paginator = ((IDocumentPaginatorSource)doc).DocumentPaginator;
        paginator.PageSize = new Size(print.PrintableAreaWidth, print.PrintableAreaHeight);
        print.PrintDocument(paginator, tab.File.Title);
    }

    public async Task ExportPdfToPathAsync(EditorTab tab, string target, bool overwrite = false)
    {
        void Validate()
        {
            if (ReadingBriefExportService.ValidateTarget(target, tabs.Where(t => t.File.Path != null)
                .Select(t => t.File.Path!)) is string error) throw new IOException(error.Replace("简报", "PDF"));
            if (!Path.GetExtension(target).Equals(".pdf", StringComparison.OrdinalIgnoreCase))
                throw new IOException("请选择 .pdf 文件。");
        }
        Validate();
        string edge = new[] { Environment.SpecialFolder.ProgramFilesX86, Environment.SpecialFolder.ProgramFiles }
            .Select(folder => Path.Combine(Environment.GetFolderPath(folder), @"Microsoft\Edge\Application\msedge.exe"))
            .FirstOrDefault(File.Exists) ?? throw new IOException("未找到 Microsoft Edge，请使用打印菜单导出 PDF。");
        string html;
        if (tab.Kind == TextKind.Markdown)
        {
            var preview = new MarkdownPreview(tab.File.Text, 15, 680, tab.File.Path);
            await ReadingClipboard.WaitForImagesAsync(preview);
            html = ReadingHtmlExport.CreateDocument(preview, tab.File.Title)?.Html
                ?? throw new IOException("无法生成阅读预览。");
        }
        else html = "<!doctype html><html><head><meta charset=utf-8></head><body><pre>"
            + WebUtility.HtmlEncode(tab.File.Text) + "</pre></body></html>";
        html = html.Replace("<head>", "<head><meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; style-src 'unsafe-inline'; img-src data:\">")
            .Replace("</head>", "<style>@page{size:A4;margin:16mm}body{margin:0;color:#171717;background:white}pre{white-space:pre-wrap;overflow-wrap:anywhere;font:11pt/1.6 Consolas,'Microsoft YaHei UI',monospace}img,svg{max-width:100%}h1,h2,h3{break-after:avoid}</style></head>");
        string dir = Directory.CreateTempSubdirectory("QingyuePdf-").FullName;
        string input = Path.Combine(dir, "document.html"), output = Path.Combine(dir, "document.pdf");
        string staging = Path.Combine(Path.GetDirectoryName(target)!, Guid.NewGuid() + ".tmp");
        try
        {
            await File.WriteAllTextAsync(input, html);
            var start = new ProcessStartInfo(edge) { UseShellExecute = false, CreateNoWindow = true,
                ArgumentList = { "--headless", "--no-first-run", "--disable-extensions", "--disable-background-networking",
                    "--no-pdf-header-footer", "--user-data-dir=" + Path.Combine(dir, "profile"),
                    "--print-to-pdf=" + output, new Uri(input).AbsoluteUri } };
            using var process = Process.Start(start) ?? throw new IOException("无法启动 PDF 导出。");
            using var timeout = new CancellationTokenSource(TimeSpan.FromMinutes(2));
            try { await process.WaitForExitAsync(timeout.Token); }
            catch (OperationCanceledException)
            {
                if (!process.HasExited) process.Kill(true);
                throw new IOException("PDF 导出超时。");
            }
            // Edge may return from its launcher while the profile process is still printing.
            bool complete = false;
            for (int attempt = 0; process.ExitCode == 0 && attempt < 100; attempt++)
            {
                try
                {
                    using var file = File.Open(output, FileMode.Open, FileAccess.Read, FileShare.None);
                    if (file.Length > 100)
                    {
                        file.Seek(-64, SeekOrigin.End);
                        using var tail = new StreamReader(file, System.Text.Encoding.ASCII);
                        if (tail.ReadToEnd().Contains("%%EOF")) { complete = true; break; }
                    }
                }
                catch (IOException) { }
                await Task.Delay(100);
            }
            if (!complete)
                throw new IOException("无法生成 PDF，请尝试系统打印。");
            Validate();
            File.Copy(output, staging);
            Validate();
            File.Move(staging, target, overwrite);
        }
        finally
        {
            try { File.Delete(staging); Directory.Delete(dir, true); }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { Debug.WriteLine(ex); }
        }
    }
}
