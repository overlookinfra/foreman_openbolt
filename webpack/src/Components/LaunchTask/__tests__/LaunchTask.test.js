import React from 'react';
import { render, screen, fireEvent, waitFor } from '@testing-library/react';
import { Provider } from 'react-redux';
import { createStore } from 'redux';
import { MemoryRouter } from 'react-router-dom';
import { API } from 'foremanReact/redux/API';
import LaunchTask from '../index';

// Mock HostSelector to avoid Apollo/GraphQL dependency chain
jest.mock('../HostSelector', () => {
  const MockHostSelector = () => (
    <div data-testid="host-selector">Host Selector</div>
  );
  MockHostSelector.displayName = 'HostSelector';
  return MockHostSelector;
});

const mockStore = createStore(() => ({}));

const renderLaunchTask = state =>
  render(
    <Provider store={mockStore}>
      <MemoryRouter initialEntries={[{ state }]}>
        <LaunchTask />
      </MemoryRouter>
    </Provider>
  );

afterEach(() => {
  jest.clearAllMocks();
});

describe('LaunchTask', () => {
  beforeEach(() => {
    // useSmartProxies fetches on mount
    API.get.mockResolvedValue({
      data: {
        results: [
          { id: 1, name: 'proxy-one' },
          { id: 2, name: 'proxy-two' },
        ],
      },
    });
  });

  test('renders the form with Launch Task button', async () => {
    renderLaunchTask();
    await waitFor(() => {
      expect(screen.getByText(/Launch Task/)).toBeInTheDocument();
    });
  });

  test('renders Smart Proxy select with fetched proxies', async () => {
    renderLaunchTask();
    await waitFor(() => {
      expect(screen.getByText('proxy-one')).toBeInTheDocument();
      expect(screen.getByText('proxy-two')).toBeInTheDocument();
    });
  });

  test('Launch Task button is disabled when form is incomplete', async () => {
    renderLaunchTask();
    await waitFor(() => {
      const button = screen.getByRole('button', { name: /Launch Task/ });
      expect(button).toBeDisabled();
    });
  });

  test('Launch Task button posts the form values to the launch endpoint', async () => {
    // The form requests the proxies, the tasks, and the options in this order.
    API.get
      .mockResolvedValueOnce({
        data: { results: [{ id: 1, name: 'proxy-one' }] },
      })
      .mockResolvedValueOnce({ data: { 'mymod::install': {} } })
      .mockResolvedValueOnce({
        data: { transport: { type: ['ssh', 'winrm'], default: 'ssh' } },
      });
    API.post.mockResolvedValue({ data: { job_id: 'job-123' } });

    renderLaunchTask({
      smartProxy: { id: 1, name: 'proxy-one' },
      taskName: 'mymod::install',
      taskParameters: { name: 'nginx' },
      targets: ['host1.example.com', 'host2.example.com'],
      hostGroups: ['webservers'],
    });
    const button = screen.getByRole('button', { name: /Launch Task/ });
    await waitFor(() => expect(button).toBeEnabled());
    fireEvent.click(button);

    await waitFor(() => {
      expect(API.post).toHaveBeenCalledWith('/api/v2/openbolt/launch/task', {
        smart_proxy_id: '1',
        task_name: 'mymod::install',
        targets: 'host1.example.com,host2.example.com',
        host_groups: 'webservers',
        parameters: { name: 'nginx' },
        options: { transport: 'ssh' },
      });
    });
  });

  test('shows task select as disabled before proxy is selected', async () => {
    renderLaunchTask();
    await waitFor(() => {
      const taskSelect = screen.getByLabelText('Select Task');
      expect(taskSelect).toBeDisabled();
    });
  });

  test('renders host selector', async () => {
    renderLaunchTask();
    await waitFor(() => {
      expect(screen.getByTestId('host-selector')).toBeInTheDocument();
    });
  });
});
