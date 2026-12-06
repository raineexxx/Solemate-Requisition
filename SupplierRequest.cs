using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Net;
using System.Text;
using System.Windows.Forms;

using Button = System.Windows.Forms.Button;

namespace SolemateKicks
{
    /// <summary>One request already sent to the supplier for a delivery (usp_DelGetFollowUps).</summary>
    public class FollowUpRow
    {
        public string Kind { get; set; }
        public string Summary { get; set; }
        public DateTime DateSent { get; set; }
        public string SentBy { get; set; }
    }

    /// <summary>
    /// Paper 3.4.3 and 3.4.6: when a delivery is rejected, damaged or short, a correction / replacement
    /// (and the missing quantity) is requested from the supplier, and the request is recorded.
    /// </summary>
    public static class SupplierRequestService
    {
        public static List<FollowUpRow> GetFollowUps(int deliveryId)
        {
            using (SolemateDataContext db = new SolemateDataContext())
            {
                return db.ExecuteQuery<FollowUpRow>("EXEC dbo.usp_DelGetFollowUps {0}", deliveryId).ToList();
            }
        }

        public static void Log(int deliveryId, AppUser user, string kind, string summary)
        {
            using (SolemateDataContext db = new SolemateDataContext())
            {
                db.ExecuteCommand("EXEC dbo.usp_DelLogFollowUp {0}, {1}, {2}, {3}", deliveryId, user.UserId, kind, summary);
            }
        }

        /// <summary>The lines that need something from the supplier: rejected units and/or units still to be delivered.</summary>
        public static List<DeliveryItemRow> LinesToRequest(IEnumerable<DeliveryItemRow> items)
        {
            return items.Where(i => i.RejectedQty > 0 || i.OutstandingQty > 0).ToList();
        }

        public static string KindOf(List<DeliveryItemRow> lines)
        {
            bool rejected = lines.Any(i => i.RejectedQty > 0);
            bool missing = lines.Any(i => i.OutstandingQty > i.RejectedQty);
            if (rejected && missing) return "Correction + Follow-up";
            if (rejected) return "Correction";
            return "Follow-up";
        }
    }

    /// <summary>The written request: an HTML page (print it or save as PDF) and an e-mail to the supplier.</summary>
    public static class SupplierRequestPrinter
    {
        private static string Enc(string s) { return WebUtility.HtmlEncode(s ?? string.Empty); }

        public static string Subject(DeliveryRow d)
        {
            return "Request for delivery " + d.DeliveryRef + (string.IsNullOrWhiteSpace(d.PoRef) ? "" : " (PO " + d.PoRef + ")");
        }

        public static string Intro(string kind)
        {
            if (kind == "Correction")
                return "Some of the items we received were rejected (wrong, damaged or not as ordered). Please send a correction or replacement.";
            if (kind == "Follow-up")
                return "Part of this order has not been delivered yet. Please deliver the remaining items and confirm the delivery date.";
            return "Some of the items we received were rejected, and part of the order has not been delivered yet. " +
                   "Please send the replacement or correction, deliver the remaining items and confirm the delivery date.";
        }

        public static string LineText(DeliveryItemRow i)
        {
            string s = i.Sku + " - " + i.Brand + " " + i.Product + " (US " + i.Size + "): ordered " + i.OrderedQty +
                       ", accepted " + i.AcceptedQty;
            if (i.RejectedQty > 0) s += ", rejected " + i.RejectedQty;
            s += ", still to deliver " + i.OutstandingQty;
            if (!string.IsNullOrWhiteSpace(i.Note)) s += " [" + i.Note.Trim() + "]";
            return s;
        }

        /// <summary>Short text kept in the log.</summary>
        public static string Summary(List<DeliveryItemRow> lines)
        {
            int rej = lines.Sum(i => i.RejectedQty);
            int open = lines.Sum(i => i.OutstandingQty);
            return lines.Count + " line(s): " + rej + " pair(s) rejected, " + open + " pair(s) still to deliver.";
        }

        public static string Body(DeliveryRow d, List<DeliveryItemRow> lines, DeliverySupplier s, string fromName, bool withLines)
        {
            string kind = SupplierRequestService.KindOf(lines);
            StringBuilder b = new StringBuilder();
            b.Append("Dear ").Append(s != null && !string.IsNullOrWhiteSpace(s.ContactPerson) ? s.ContactPerson : d.SupplierName).Append(",").Append(Environment.NewLine).Append(Environment.NewLine);
            b.Append("Delivery ").Append(d.DeliveryRef);
            if (!string.IsNullOrWhiteSpace(d.PoRef)) b.Append(" / purchase order ").Append(d.PoRef);
            b.Append(Environment.NewLine).Append(Intro(kind)).Append(Environment.NewLine).Append(Environment.NewLine);
            if (withLines)
            {
                foreach (DeliveryItemRow i in lines) b.Append("- ").Append(LineText(i)).Append(Environment.NewLine);
                b.Append(Environment.NewLine);
            }
            else
            {
                b.Append("The list of items is on the attached page.").Append(Environment.NewLine).Append(Environment.NewLine);
            }
            b.Append("Kindly reply with the replacement / delivery date. Quote the PO number on the delivery receipt.").Append(Environment.NewLine).Append(Environment.NewLine);
            b.Append("Regards,").Append(Environment.NewLine).Append(fromName).Append(Environment.NewLine).Append("Solemate Kicks");
            return b.ToString();
        }

        public static string SaveHtml(DeliveryRow d, List<DeliveryItemRow> lines, DeliverySupplier s, string fromName)
        {
            string kind = SupplierRequestService.KindOf(lines);
            StringBuilder b = new StringBuilder();
            b.Append("<!DOCTYPE html><html><head><meta charset='utf-8'><title>").Append(Enc(Subject(d))).Append("</title>");
            b.Append("<style>body{font-family:Segoe UI,Arial,sans-serif;margin:40px;color:#222}h1{color:#C8102E;margin:0}");
            b.Append("table{border-collapse:collapse;width:100%;margin-top:18px}th,td{border:1px solid #ccc;padding:6px 8px;text-align:left}");
            b.Append("th{background:#f3f3f3}td.n,th.n{text-align:right}.meta td{border:none;padding:2px 8px 2px 0}</style></head><body>");
            b.Append("<h1>REQUEST TO SUPPLIER</h1><div>Solemate Kicks - ").Append(Enc(kind)).Append("</div>");
            b.Append("<table class='meta'><tr><td><b>Supplier</b></td><td>").Append(Enc(d.SupplierName)).Append("</td>");
            b.Append("<td><b>Date</b></td><td>").Append(DateTime.Now.ToString("MMMM d, yyyy")).Append("</td></tr>");
            b.Append("<tr><td><b>Delivery</b></td><td>").Append(Enc(d.DeliveryRef)).Append("</td>");
            b.Append("<td><b>Purchase order</b></td><td>").Append(Enc(d.PoRef)).Append("</td></tr>");
            b.Append("<tr><td><b>Expected date</b></td><td>").Append(d.ExpectedDate.HasValue ? d.ExpectedDate.Value.ToString("MMMM d, yyyy") : "").Append("</td>");
            b.Append("<td><b>Requisition</b></td><td>").Append(Enc(d.RequisitionRef)).Append("</td></tr></table>");
            b.Append("<p>").Append(Enc(Intro(kind))).Append("</p>");
            b.Append("<table><tr><th>SKU</th><th>Brand</th><th>Product</th><th class='n'>Size (US)</th><th class='n'>Ordered</th><th class='n'>Accepted</th><th class='n'>Rejected</th><th class='n'>Still to deliver</th><th>Note</th></tr>");
            foreach (DeliveryItemRow i in lines)
            {
                b.Append("<tr><td>").Append(Enc(i.Sku)).Append("</td><td>").Append(Enc(i.Brand)).Append("</td><td>").Append(Enc(i.Product))
                 .Append("</td><td class='n'>").Append(i.Size).Append("</td><td class='n'>").Append(i.OrderedQty)
                 .Append("</td><td class='n'>").Append(i.AcceptedQty).Append("</td><td class='n'>").Append(i.RejectedQty)
                 .Append("</td><td class='n'>").Append(i.OutstandingQty).Append("</td><td>").Append(Enc(i.Note)).Append("</td></tr>");
            }
            b.Append("</table>");
            b.Append("<p style='margin-top:30px'>Please confirm the replacement / delivery date by reply. Quote the PO number on the delivery receipt.</p>");
            b.Append("<p style='margin-top:40px'>Sent by: ").Append(Enc(fromName)).Append("</p>");
            b.Append("</body></html>");

            string folder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments), "Solemate Supplier Requests");
            Directory.CreateDirectory(folder);
            string path = Path.Combine(folder, d.DeliveryRef + "-request-" + DateTime.Now.ToString("yyyyMMdd-HHmm") + ".html");
            File.WriteAllText(path, b.ToString(), new UTF8Encoding(true));
            return path;
        }

        public static void Open(string path)
        {
            Process.Start(new ProcessStartInfo(path) { UseShellExecute = true });
        }

        public static void OpenEmail(DeliveryRow d, List<DeliveryItemRow> lines, DeliverySupplier s, string fromName)
        {
            string to = s == null ? string.Empty : (s.Email ?? string.Empty);
            string body = Body(d, lines, s, fromName, true);
            string uri = "mailto:" + to + "?subject=" + Uri.EscapeDataString(Subject(d)) + "&body=" + Uri.EscapeDataString(body);
            if (uri.Length > 1800)   // a very long mailto link is refused by some mail programs
            {
                body = Body(d, lines, s, fromName, false);
                uri = "mailto:" + to + "?subject=" + Uri.EscapeDataString(Subject(d)) + "&body=" + Uri.EscapeDataString(body);
            }
            Process.Start(new ProcessStartInfo(uri) { UseShellExecute = true });
        }
    }

    /// <summary>Shows what will be asked of the supplier; one click saves the written page, opens the e-mail and logs the request.</summary>
    public class SupplierRequestDialog : Form
    {
        private readonly DeliveryRow _d;
        private readonly List<DeliveryItemRow> _lines;
        private readonly DeliverySupplier _supplier;
        private readonly AppUser _user;

        public SupplierRequestDialog(DeliveryRow d, List<DeliveryItemRow> lines, DeliverySupplier supplier, AppUser user)
        {
            _d = d;
            _lines = lines;
            _supplier = supplier;
            _user = user;

            Text = "Ask supplier - " + d.DeliveryRef;
            ClientSize = new Size(760, 470);
            MinimumSize = new Size(620, 380);
            StartPosition = FormStartPosition.CenterParent;
            BackColor = Theme.Canvas;
            Font = Theme.FontBody;
            ShowInTaskbar = false;

            string to = supplier == null || string.IsNullOrWhiteSpace(supplier.Email)
                ? "NO E-MAIL ADDRESS on file - add it in the supplier record, or send the saved page yourself."
                : "To: " + supplier.Email;

            Label lbl = new Label
            {
                Text = d.SupplierName + "  |  " + d.DeliveryRef + "  |  " + SupplierRequestService.KindOf(lines) + Environment.NewLine + to,
                Dock = DockStyle.Top,
                Height = 56,
                Padding = new Padding(12, 8, 12, 0),
                Font = Theme.FontBold,
                ForeColor = Theme.Ink
            };

            TextBox txt = new TextBox
            {
                Multiline = true,
                ReadOnly = true,
                ScrollBars = ScrollBars.Vertical,
                Dock = DockStyle.Fill,
                Font = Theme.FontBody,
                BackColor = Theme.White,
                Text = SupplierRequestPrinter.Body(d, lines, supplier, user.FullName, true)
            };

            Panel card = Theme.MakeCard(new Padding(10));
            card.Controls.Add(txt);

            Button btnSend = Theme.MakeButton("SAVE PAGE + OPEN E-MAIL", 250, true, OnSend);
            Button btnClose = Theme.MakeButton("CLOSE", 100, false, delegate { DialogResult = DialogResult.Cancel; });
            FlowLayoutPanel bottom = new FlowLayoutPanel
            {
                Dock = DockStyle.Bottom,
                Height = 52,
                BackColor = Theme.White,
                FlowDirection = FlowDirection.RightToLeft,
                Padding = new Padding(8, 8, 8, 0)
            };
            bottom.Controls.Add(btnClose);
            bottom.Controls.Add(btnSend);

            Controls.Add(card);
            Controls.Add(bottom);
            Controls.Add(lbl);
            CancelButton = btnClose;
        }

        private void OnSend(object sender, EventArgs e)
        {
            try
            {
                string path = SupplierRequestPrinter.SaveHtml(_d, _lines, _supplier, _user.FullName);
                SupplierRequestService.Log(_d.DeliveryId, _user, SupplierRequestService.KindOf(_lines), SupplierRequestPrinter.Summary(_lines));
                SupplierRequestPrinter.Open(path);
                SupplierRequestPrinter.OpenEmail(_d, _lines, _supplier, _user.FullName);
                DialogResult = DialogResult.OK;
            }
            catch (Exception ex)
            {
                MessageBox.Show(this, ex.Message, "Solemate", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            }
        }
    }
}