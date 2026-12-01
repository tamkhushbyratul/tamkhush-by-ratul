-- TAMKHUSH BY RATUL: product discount + coupon targeting migration
-- Run in Supabase SQL Editor. This is additive and does not alter index/admin files.

-- 1) Product-level final discount price.
ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS discount_price numeric(12,2) NOT NULL DEFAULT 0;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.products'::regclass
      AND conname = 'products_discount_price_nonnegative'
  ) THEN
    ALTER TABLE public.products
      ADD CONSTRAINT products_discount_price_nonnegative
      CHECK (discount_price >= 0);
  END IF;
END $$;

-- 2) Coupons.
CREATE TABLE IF NOT EXISTS public.coupons (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text NOT NULL UNIQUE,
  title text NOT NULL,
  description text,
  coupon_type text NOT NULL CHECK (coupon_type IN (
    'free_shipping','percentage_discount','fixed_discount','free_gift',
    'buy_x_get_y','bundle_discount','custom_offer'
  )),
  discount_value numeric(12,2) NOT NULL DEFAULT 0,
  max_discount numeric(12,2),
  min_order_amount numeric(12,2) NOT NULL DEFAULT 0,
  gift_product_id uuid REFERENCES public.products(id) ON DELETE SET NULL,
  gift_name text,
  gift_description text,
  buy_quantity integer,
  get_quantity integer,
  custom_offer_details text,
  usage_limit integer,
  per_customer_limit integer NOT NULL DEFAULT 1,
  starts_at timestamptz,
  expires_at timestamptz,
  is_active boolean NOT NULL DEFAULT true,
  created_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.coupon_products (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  coupon_id uuid NOT NULL REFERENCES public.coupons(id) ON DELETE CASCADE,
  product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT coupon_products_coupon_product_unique UNIQUE (coupon_id, product_id)
);

CREATE TABLE IF NOT EXISTS public.coupon_redemptions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  coupon_id uuid NOT NULL REFERENCES public.coupons(id) ON DELETE RESTRICT,
  order_id uuid UNIQUE REFERENCES public.orders(id) ON DELETE SET NULL,
  customer_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  customer_phone text,
  coupon_code text NOT NULL,
  discount_amount numeric(12,2) NOT NULL DEFAULT 0,
  gift_details jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- Add expected optional columns safely when the tables already existed.
ALTER TABLE public.coupons ADD COLUMN IF NOT EXISTS description text;
ALTER TABLE public.coupons ADD COLUMN IF NOT EXISTS max_discount numeric(12,2);
ALTER TABLE public.coupons ADD COLUMN IF NOT EXISTS min_order_amount numeric(12,2) NOT NULL DEFAULT 0;
ALTER TABLE public.coupons ADD COLUMN IF NOT EXISTS gift_product_id uuid REFERENCES public.products(id) ON DELETE SET NULL;
ALTER TABLE public.coupons ADD COLUMN IF NOT EXISTS gift_name text;
ALTER TABLE public.coupons ADD COLUMN IF NOT EXISTS gift_description text;
ALTER TABLE public.coupons ADD COLUMN IF NOT EXISTS buy_quantity integer;
ALTER TABLE public.coupons ADD COLUMN IF NOT EXISTS get_quantity integer;
ALTER TABLE public.coupons ADD COLUMN IF NOT EXISTS custom_offer_details text;
ALTER TABLE public.coupons ADD COLUMN IF NOT EXISTS usage_limit integer;
ALTER TABLE public.coupons ADD COLUMN IF NOT EXISTS per_customer_limit integer NOT NULL DEFAULT 1;
ALTER TABLE public.coupons ADD COLUMN IF NOT EXISTS starts_at timestamptz;
ALTER TABLE public.coupons ADD COLUMN IF NOT EXISTS expires_at timestamptz;
ALTER TABLE public.coupons ADD COLUMN IF NOT EXISTS is_active boolean NOT NULL DEFAULT true;
ALTER TABLE public.coupons ADD COLUMN IF NOT EXISTS created_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.coupons ADD COLUMN IF NOT EXISTS created_at timestamptz NOT NULL DEFAULT now();
ALTER TABLE public.coupons ADD COLUMN IF NOT EXISTS updated_at timestamptz NOT NULL DEFAULT now();

ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS coupon_id uuid REFERENCES public.coupons(id) ON DELETE SET NULL;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS coupon_code text;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS coupon_discount numeric(12,2) NOT NULL DEFAULT 0;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS coupon_gift_details jsonb;

CREATE INDEX IF NOT EXISTS coupons_active_validity_idx
  ON public.coupons (is_active, starts_at, expires_at);
CREATE INDEX IF NOT EXISTS coupon_products_product_idx
  ON public.coupon_products (product_id);
CREATE INDEX IF NOT EXISTS coupon_redemptions_coupon_idx
  ON public.coupon_redemptions (coupon_id);
CREATE INDEX IF NOT EXISTS coupon_redemptions_phone_idx
  ON public.coupon_redemptions (customer_phone);

-- 3) RLS: public can read active offers/target links; only staff manage them.
ALTER TABLE public.coupons ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.coupon_products ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.coupon_redemptions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Public read active coupons" ON public.coupons;
CREATE POLICY "Public read active coupons" ON public.coupons
  FOR SELECT TO anon, authenticated
  USING (is_active = true AND (starts_at IS NULL OR starts_at <= now())
         AND (expires_at IS NULL OR expires_at >= now()));

DROP POLICY IF EXISTS "Staff manage coupons" ON public.coupons;
CREATE POLICY "Staff manage coupons" ON public.coupons
  FOR ALL TO authenticated
  USING (public.is_staff()) WITH CHECK (public.is_staff());

DROP POLICY IF EXISTS "Public read coupon products" ON public.coupon_products;
CREATE POLICY "Public read coupon products" ON public.coupon_products
  FOR SELECT TO anon, authenticated USING (true);

DROP POLICY IF EXISTS "Staff manage coupon products" ON public.coupon_products;
CREATE POLICY "Staff manage coupon products" ON public.coupon_products
  FOR ALL TO authenticated
  USING (public.is_staff()) WITH CHECK (public.is_staff());

DROP POLICY IF EXISTS "Staff read coupon redemptions" ON public.coupon_redemptions;
CREATE POLICY "Staff read coupon redemptions" ON public.coupon_redemptions
  FOR SELECT TO authenticated USING (public.is_staff());

GRANT SELECT ON public.coupons, public.coupon_products TO anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.coupons, public.coupon_products TO authenticated;
GRANT SELECT ON public.coupon_redemptions TO authenticated;
