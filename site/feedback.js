// The feedback form. Saves to D-Plane's Supabase project through
// send_feedback, which checks the text and limits how much can be sent. The
// key is the publishable one the app ships with; it's meant to be public.
const SUPABASE_URL = "https://syrkbwyjejfmrehhphdi.supabase.co";
const SUPABASE_KEY = "sb_publishable_5f2bBcEjuwYGTPMkF38RUg_KesaWmZ1";

const form = document.getElementById("feedback-form");
const status = document.getElementById("feedback-status");
const button = form.querySelector("button");
form.hidden = false;

form.addEventListener("submit", async (event) => {
  event.preventDefault();
  const fields = new FormData(form);
  button.disabled = true;
  status.textContent = "Sending…";
  try {
    const response = await fetch(`${SUPABASE_URL}/rest/v1/rpc/send_feedback`, {
      method: "POST",
      headers: { apikey: SUPABASE_KEY, "Content-Type": "application/json" },
      body: JSON.stringify({
        p_kind: fields.get("kind"),
        p_message: fields.get("message"),
        p_email: fields.get("email") || null,
        p_source: "web",
      }),
    });
    if (response.ok) {
      form.reset();
      status.textContent = "Thanks, we got it. We read every message.";
    } else {
      const error = await response.json().catch(() => ({}));
      // DP002 and DP003 are written for the person sending.
      if (!["DP002", "DP003"].includes(error.code)) throw new Error(error.message);
      status.textContent = error.message;
    }
  } catch {
    status.textContent = "That didn’t send. Try again, or email dan.finkel@gmail.com.";
  } finally {
    button.disabled = false;
  }
});
