-- حذف امن آگهی منتشرشده از پنل مدیریت رَسا ملک
CREATE OR REPLACE FUNCTION public.admin_delete_property(p_property_id bigint)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE v_status text;
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.admin_users WHERE user_id=auth.uid()
  ) THEN RAISE EXCEPTION 'اجازه حذف آگهی را ندارید'; END IF;
  SELECT approval_status INTO v_status FROM public.properties
   WHERE id=p_property_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'آگهی موردنظر پیدا نشد'; END IF;
  IF v_status<>'approved' THEN RAISE EXCEPTION 'از این بخش فقط آگهی منتشرشده قابل حذف است'; END IF;
  DELETE FROM public.payment_submissions WHERE property_id=p_property_id;
  DELETE FROM public.properties WHERE id=p_property_id AND approval_status='approved';
  RETURN true;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_delete_property(bigint) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.admin_delete_property(bigint) TO authenticated;
