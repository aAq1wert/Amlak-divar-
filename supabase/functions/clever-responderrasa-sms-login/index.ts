// Rasa Malak SMS login bridge.
// This function verifies the one-time SMS code through the existing rasa-sms-
// function, then creates a Supabase magic-link token for the existing member.
// Never expose SUPABASE_SERVICE_ROLE_KEY to the browser.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function reply(body: Record<string, unknown>, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function normalizeMobile(value: unknown): string | null {
  let phone = String(value ?? "").replace(/[\s\-()]/g, "");
  if (/^\+?98/.test(phone)) phone = "0" + phone.replace(/^\+?98/, "");
  if (/^9\d{9}$/.test(phone)) phone = "0" + phone;
  return /^09\d{9}$/.test(phone) ? phone : null;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return reply({ success: false, message: "Method not allowed" }, 405);

  try {
    const { phone: rawPhone, code: rawCode } = await req.json();
    const phone = normalizeMobile(rawPhone);
    const code = String(rawCode ?? "").trim();
    if (!phone || !/^\d{5}$/.test(code)) {
      return reply({ success: false, message: "شماره موبایل یا کد تأیید معتبر نیست." }, 400);
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!supabaseUrl || !serviceKey) {
      console.error("Missing Supabase function environment configuration.");
      return reply({ success: false, message: "تنظیمات ورود پیامکی کامل نیست." }, 500);
    }

    // Verify and consume the OTP using the already deployed SMS function.
    const otpResponse = await fetch(
      `${supabaseUrl}/functions/v1/rasa-sms-?action=verify-otp`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "apikey": serviceKey,
          "Authorization": `Bearer ${serviceKey}`,
        },
        body: JSON.stringify({ phone, code }),
      },
    );

    const otpResult = await otpResponse.json().catch(() => ({}));
    if (!otpResponse.ok || otpResult?.success !== true || otpResult?.verified !== true) {
      return reply({ success: false, message: "کد تأیید اشتباه است یا اعتبار آن تمام شده است." }, 400);
    }

    const admin = createClient(supabaseUrl, serviceKey, {
      auth: { autoRefreshToken: false, persistSession: false },
    });

    // SMS login is initially limited to members who already have a profile.
    // New members can still use the existing signup form; this avoids duplicate Auth users.
    const { data: profile, error: profileError } = await admin
      .from("rasa_member_profiles")
      .select("user_id, mobile")
      .eq("mobile", phone)
      .maybeSingle();

    if (profileError || !profile?.user_id) {
      return reply({ success: false, message: "برای این شماره حساب کاربری پیدا نشد. ابتدا ثبت‌نام کنید." }, 404);
    }

    const { data: userResult, error: userError } = await admin.auth.admin.getUserById(profile.user_id);
    const email = userResult?.user?.email;
    if (userError || !email) {
      console.error("Could not resolve the existing member Auth account.");
      return reply({ success: false, message: "حساب کاربری قابل ورود نیست؛ با پشتیبانی تماس بگیرید." }, 500);
    }

    // Generate a one-time Supabase magic-link token. The browser exchanges this
    // token with auth.verifyOtp() to establish a genuine Supabase Auth session.
    const { data: linkData, error: linkError } = await admin.auth.admin.generateLink({
      type: "magiclink",
      email,
    });

    const tokenHash = linkData?.properties?.hashed_token;
    if (linkError || !tokenHash) {
      console.error("Supabase could not generate a magic-link token.");
      return reply({ success: false, message: "ساخت نشست ورود انجام نشد؛ دوباره تلاش کنید." }, 500);
    }

    return reply({ success: true, token_hash: tokenHash });
  } catch (error) {
    console.error("SMS login bridge failed:", error instanceof Error ? error.message : "unknown error");
    return reply({ success: false, message: "درخواست ورود پیامکی انجام نشد." }, 500);
  }
});
