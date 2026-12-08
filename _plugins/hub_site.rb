# frozen_string_literal: true
# 우아보호수 시군구 · 시군구×수종 페이지 설정
require 'json'
require_relative 'hub_common'

module WooaHubSite
  ALIAS = {
    '느티' => '느티나무', '은행' => '은행나무', '팽' => '팽나무', '회화' => '회화나무', '상수리' => '상수리나무',
    '물푸레' => '물푸레나무', '측백' => '측백나무', '왕버들나무' => '왕버들', '해송' => '곰솔', '적송' => '소나무',
    '육송' => '소나무', '엄나무' => '음나무', 'zelkovaserrata' => '느티나무', 'ginkgobiloba' => '은행나무',
    'sophorajaponica' => '회화나무', 'pinusdensiflora' => '소나무', 'pinusthunbergii' => '곰솔',
    'salixkoreensisanderss.' => '버드나무', 'salixglandulosaseem' => '왕버들', 'celtissinensis' => '팽나무'
  }.freeze

  # 표기가 제각각인 수종명 정리 ("느 티", "팽나무2번목", "팽나무,은행나무" 등)
  def self.species(value)
    s = value.to_s.split(/[,+·\/]/).first.to_s.gsub(/\s+/, '').sub(/\d+번목\z/, '').sub(/\(.*\)\z/, '')
    s = ALIAS.fetch(s.downcase, s)
    s.empty? || s =~ /\A[A-Za-z.]+\z/ ? '기타' : s
  end

  # 원본은 둘레·높이에 m와 cm가 섞여 있다 → m로 통일, 있을 수 없는 값은 버린다
  def self.girth_m(value)
    v = value.to_f
    m = v <= 30 ? v : v / 100
    m >= 0.3 && m <= 20 ? m.round(2) : nil
  end

  def self.height_m(value)
    v = value.to_f
    m = v <= 60 ? v : (v >= 100 ? v / 100 : 0)
    m >= 1 && m <= 60 ? m.round(1) : nil
  end

  def self.num(value)
    value == value.to_i ? value.to_i : value
  end

  MONTHS = %w[Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec].freeze

  # 엑셀이 날짜로 바꿔 버린 지정번호("Mar-10")를 원래 모양("2010-03")으로
  def self.designation(value)
    m = value.to_s.match(/\A([A-Z][a-z]{2})-(\d{2})\z/)
    i = m && MONTHS.index(m[1])
    i ? format('20%s-%02d', m[2], i + 1) : value.to_s
  end

  # 원본에 완전히 같은 행이 반복 등록돼 있어 한 번만 센다
  def self.dedupe(rows)
    rows.uniq do |r|
      [r['addr'].to_s.delete(' '), r['treeName'], r['species'], r['age'].to_i,
       r['height'].to_f, r['girth'].to_f, designation(r['designationNo'])]
    end
  end

  class Generator < Jekyll::Generator
    safe true
    priority :low

    def generate(site)
      file = File.join(site.source, '_rawdata/tree.json')
      return unless File.exist?(file)

      raw = JSON.parse(File.read(file, encoding: 'utf-8')).reject { |r| r['slug'].to_s.empty? }
      items = WooaHubSite.dedupe(raw).map do |t|
        t = t.merge('height' => WooaHubSite.height_m(t['height']), 'girth' => WooaHubSite.girth_m(t['girth']))
        sp = WooaHubSite.species(t['species'])
        extra = []
        extra << "수령 약 #{t['age']}년" if t['age'].to_i.positive?
        extra << "높이 #{WooaHubSite.num(t['height'])}m" if t['height']
        extra << "둘레 #{WooaHubSite.num(t['girth'])}m" if t['girth']
        { name: t['treeName'], url: "/tree/#{t['slug']}/", sido: t['doShort'], sido_slug: t['doShort'],
          city: t['sigungu'].to_s, cat: sp, cat_slug: WooaHub.slugify(sp), addr: t['addr'], phone: nil,
          lat: t['lat'], lng: t['lng'], extra: extra.join(' · '), raw: t }
      end

      builder = WooaHub::Builder.new(site, items, conf)
      n = builder.build
      WooaHub.link_regions(site, items, builder, 'do_name')
      Jekyll.logger.info 'HubGenerator:', "시군구·수종 페이지 #{n}개"
    end

    private

    def conf
      {
        noun: '보호수',
        cat_label: '수종',
        combo_label: ->(cat) { cat == '기타' ? '기타 수종 보호수' : "#{cat} 보호수" },
        source: '전국보호수표준데이터 기준입니다. 수령·높이·둘레는 지정 당시 또는 조사 시점 값일 수 있습니다. 사유지에 있는 나무는 출입에 주의하세요.',
        stats: method(:stats),
        sigungu_faq: method(:sigungu_faq),
        combo_faq: method(:combo_faq)
      }
    end

    def top(list, key)
      list.select { |i| i[:raw][key].to_f.positive? }.max_by { |i| i[:raw][key].to_f }
    end

    def stats(list)
      lines = []
      if (t = top(list, 'age'))
        lines << "가장 오래된 나무: #{t[:name]} (약 #{t[:raw]['age']}년)"
      end
      if (t = top(list, 'height'))
        lines << "가장 키가 큰 나무: #{t[:name]} (#{WooaHubSite.num(t[:raw]['height'])}m)"
      end
      if (t = top(list, 'girth'))
        lines << "둘레가 가장 큰 나무: #{t[:name]} (#{WooaHubSite.num(t[:raw]['girth'])}m)"
      end
      ages = list.map { |i| i[:raw]['age'].to_i }.select(&:positive?)
      lines << "평균 수령: 약 #{(ages.sum / ages.size.to_f).round}년" if ages.size >= 2
      return '' if lines.empty?

      %(<ul class="hub-facts">#{lines.map { |l| "<li>#{WooaHub.h(l)}</li>" }.join}</ul>)
    end

    def sigungu_faq(_sido, city, list, cats)
      faq = [["#{city}의 보호수는 몇 그루인가요?", "등록 기준 #{list.size}건입니다. #{cats.first(4).map { |c, n| "#{c} #{n}건" }.join(', ')}입니다."]]
      if (t = top(list, 'age'))
        faq << ["#{city}에서 가장 오래된 보호수는?", "#{t[:name]}#{WooaHub.josa(t[:name], '이', '가')} 약 #{t[:raw]['age']}년으로 가장 오래된 것으로 등록돼 있습니다."]
      end
      faq << ['보호수는 무엇인가요?', '노목·거목·희귀목처럼 보존 가치가 있어 지방자치단체가 지정해 관리하는 나무입니다.']
    end

    def combo_faq(_sido, city, cat, list, near)
      faq = [["#{city}의 #{cat} 보호수는 몇 건인가요?", "#{list.size}건이 등록돼 있습니다."]]
      if (t = top(list, 'age'))
        faq << ["그중 가장 오래된 나무는?", "#{t[:name]} (약 #{t[:raw]['age']}년)입니다."]
      end
      unless near.empty?
        d, i = near.first
        faq << ["#{city} 밖에서 가까운 나무는?", "#{i[:sido]} #{i[:city]}의 #{i[:name]}#{WooaHub.josa(i[:name], '이', '가')} #{city} 중심에서 직선거리 약 #{d.round(1)}km입니다."]
      end
      faq
    end
  end
end
