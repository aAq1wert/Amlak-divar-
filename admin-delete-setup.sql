-- حذف امن آگهی از پنل مدیریت رَسا ملک
-- فقط مدیر ثبت‌شده در جدول admin_users اجازه اجرا دارد.
CREATE OR REPLACE FUNCTION public.admin_delete_property(p_property_id bigint)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.admin_users WHERE user_id = auth.uid()
  ) THEN
    RAISE EXCEPTION 'اجازه حذف آگهی را ندارید';
  END IF;

  DELETE FROM public.payment_submissions
  WHERE property_id = p_property_id;

  DELETE FROM public.properties
  WHERE id = p_property_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'آگهی موردنظر پیدا نشد';
  END IF;

  RETURN true;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_delete_property(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_delete_property(bigint) TO authenticated;
