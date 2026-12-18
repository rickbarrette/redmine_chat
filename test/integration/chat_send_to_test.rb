require File.expand_path('../test_helper', __dir__)

# "Send to…" (the :view_send_to_links hook) and who could open what it links to
class ChatSendToTest < Redmine::IntegrationTest
  include ChatTestHelper
  fixtures(*CHAT_FIXTURES)

  setup { setup_chat }
  teardown { teardown_chat }

  # As another plugin's page calls it
  def send_to_link(user, **context)
    User.current = user
    ApplicationController.renderer.render(inline: '<%= call_hook(:view_send_to_links, context) %>', locals: { context: context }, layout: false)
  ensure
    User.current = nil
  end

  def test_the_hook_draws_the_link_for_people_who_chat
    context = { url: '/estimates/doc?id=5', title: 'Estimate #1068 – <Jane>', permissions: [:view_customers, :write_estimates] }
    link = Nokogiri::HTML5.fragment(send_to_link(rhill, **context)).at_css('a.chat-send-to')
    assert_nil link, 'rhill may not chat'

    link = Nokogiri::HTML5.fragment(send_to_link(dlopper, **context)).at_css('a.chat-send-to')
    assert_equal '/estimates/doc?id=5', link['data-url']
    assert_equal 'Estimate #1068 – <Jane>', link['data-title']
    assert_equal 'view_customers,write_estimates', link['data-permissions']

    link = Nokogiri::HTML5.fragment(send_to_link(dlopper, url: '/x', title: 'X')).at_css('a.chat-send-to')
    assert_nil link['data-permissions']
    assert_equal '', send_to_link(dlopper, title: 'No address').strip
  end

  def test_people_say_whether_they_could_open_it
    Role.find(2).remove_permission!(:manage_news)
    log_user('admin', 'admin')
    get '/chat/users'
    assert(response.parsed_body['users'].none? { |u| u.key?('can_open') })

    get '/chat/users', params: { permissions: 'manage_news,no_such_permission' }
    people = response.parsed_body['users'].index_by { |u| u['id'] }
    assert_equal false, people[3]['can_open']

    # Any one of them is enough
    Role.find(2).add_permission!(:manage_news)
    get '/chat/users', params: { permissions: 'manage_wiki,manage_news' }
    assert_equal true, response.parsed_body['users'].index_by { |u| u['id'] }[3]['can_open']
  end

  def test_the_message_links_the_title
    message = say(direct_chat, dlopper, "[Estimate #1068 – A\\_B \\[x\\]](https://shop.test/estimates/doc?id=5)\nCan you price this?")
    html = Nokogiri::HTML5.fragment(message.as_json_for(dlopper)[:html])
    assert_equal 'https://shop.test/estimates/doc?id=5', html.at_css('a')['href']
    assert_equal 'Estimate #1068 – A_B [x]', html.at_css('a').text
  end
end
